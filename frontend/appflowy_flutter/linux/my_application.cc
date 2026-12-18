#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <gio/gio.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif
#include <cstring>

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char **dart_entrypoint_arguments;
  GtkWindow *window;
  FlMethodChannel *tray_channel;
  gboolean keep_in_tray;
  gboolean explicitly_quitting;
  gboolean start_minimized;
  GDBusConnection *session_bus;
  guint sni_reg_id;
  guint menu_reg_id;
  guint sni_watch_id;
  guint quit_fallback_source_id;
  guint menu_revision;
  gchar *tray_title;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

static const gchar *kSniIntrospectionXml =
    "<node>"
    "  <interface name='org.kde.StatusNotifierItem'>"
    "    <method name='Activate'>"
    "      <arg type='i' name='x' direction='in'/>"
    "      <arg type='i' name='y' direction='in'/>"
    "    </method>"
    "    <method name='SecondaryActivate'>"
    "      <arg type='i' name='x' direction='in'/>"
    "      <arg type='i' name='y' direction='in'/>"
    "    </method>"
    "    <property name='Category' type='s' access='read'/>"
    "    <property name='Id' type='s' access='read'/>"
    "    <property name='Title' type='s' access='read'/>"
    "    <property name='Status' type='s' access='read'/>"
    "    <property name='IconName' type='s' access='read'/>"
    "    <property name='Menu' type='o' access='read'/>"
    "    <property name='ItemIsMenu' type='b' access='read'/>"
    "    <signal name='NewTitle'/>"
    "    <signal name='NewStatus'>"
    "      <arg type='s' name='status'/>"
    "    </signal>"
    "  </interface>"
    "</node>";

static const gchar *kMenuIntrospectionXml =
    "<node>"
    "  <interface name='com.canonical.dbusmenu'>"
    "    <method name='GetLayout'>"
    "      <arg type='i' name='parentId' direction='in'/>"
    "      <arg type='i' name='recursionDepth' direction='in'/>"
    "      <arg type='as' name='propertyNames' direction='in'/>"
    "      <arg type='u' name='revision' direction='out'/>"
    "      <arg type='(ia{sv}av)' name='layout' direction='out'/>"
    "    </method>"
    "    <method name='GetGroupProperties'>"
    "      <arg type='ai' name='ids' direction='in'/>"
    "      <arg type='as' name='propertyNames' direction='in'/>"
    "      <arg type='a(ia{sv})' name='properties' direction='out'/>"
    "    </method>"
    "    <method name='GetProperty'>"
    "      <arg type='i' name='id' direction='in'/>"
    "      <arg type='s' name='name' direction='in'/>"
    "      <arg type='v' name='value' direction='out'/>"
    "    </method>"
    "    <method name='Event'>"
    "      <arg type='i' name='id' direction='in'/>"
    "      <arg type='s' name='eventId' direction='in'/>"
    "      <arg type='v' name='data' direction='in'/>"
    "      <arg type='u' name='timestamp' direction='in'/>"
    "    </method>"
    "    <method name='AboutToShow'>"
    "      <arg type='i' name='id' direction='in'/>"
    "      <arg type='b' name='needUpdate' direction='out'/>"
    "    </method>"
    "    <signal name='LayoutUpdated'>"
    "      <arg type='u' name='revision'/>"
    "      <arg type='i' name='parent'/>"
    "    </signal>"
    "  </interface>"
    "</node>";

static void show_main_window(MyApplication *self) {
  if (self->window != nullptr) {
    gtk_widget_show(GTK_WIDGET(self->window));
    gtk_window_deiconify(self->window);
    gtk_window_present(self->window);
  }
}

static gboolean force_quit_timeout_cb(gpointer user_data) {
  MyApplication *self = MY_APPLICATION(user_data);
  self->quit_fallback_source_id = 0;
  self->explicitly_quitting = TRUE;
  g_application_quit(G_APPLICATION(self));
  return G_SOURCE_REMOVE;
}

static void trigger_graceful_quit(MyApplication *self) {
  self->explicitly_quitting = TRUE;
  if (self->tray_channel != nullptr) {
    fl_method_channel_invoke_method(
        self->tray_channel, "onTrayQuit", nullptr, nullptr, nullptr, nullptr);
    if (self->quit_fallback_source_id == 0) {
      self->quit_fallback_source_id =
          g_timeout_add(4000, force_quit_timeout_cb, self);
    }
  } else {
    g_application_quit(G_APPLICATION(self));
  }
}

static GVariant *build_menu_item(gint32 id, const gchar *label,
                                 const gchar *type) {
  GVariantBuilder props;
  g_variant_builder_init(&props, G_VARIANT_TYPE("a{sv}"));
  if (label != nullptr) {
    g_variant_builder_add(&props, "{sv}", "label",
                          g_variant_new_string(label));
  }
  if (type != nullptr) {
    g_variant_builder_add(&props, "{sv}", "type", g_variant_new_string(type));
  }
  g_variant_builder_add(&props, "{sv}", "enabled",
                        g_variant_new_boolean(TRUE));
  g_variant_builder_add(&props, "{sv}", "visible",
                        g_variant_new_boolean(TRUE));

  GVariantBuilder empty_children;
  g_variant_builder_init(&empty_children, G_VARIANT_TYPE("av"));
  return g_variant_new("(ia{sv}av)", id, &props, &empty_children);
}

static void handle_sni_method_call(GDBusConnection *connection,
                                   const gchar *sender,
                                   const gchar *object_path,
                                   const gchar *interface_name,
                                   const gchar *method_name,
                                   GVariant *parameters,
                                   GDBusMethodInvocation *invocation,
                                   gpointer user_data) {
  MyApplication *self = MY_APPLICATION(user_data);
  if (g_strcmp0(method_name, "Activate") == 0 ||
      g_strcmp0(method_name, "SecondaryActivate") == 0) {
    show_main_window(self);
    g_dbus_method_invocation_return_value(invocation, nullptr);
    return;
  }
  g_dbus_method_invocation_return_dbus_error(
      invocation, "org.freedesktop.DBus.Error.UnknownMethod",
      "Unknown StatusNotifierItem method");
}

static GVariant *handle_sni_get_property(GDBusConnection *connection,
                                         const gchar *sender,
                                         const gchar *object_path,
                                         const gchar *interface_name,
                                         const gchar *property_name,
                                         GError **error, gpointer user_data) {
  MyApplication *self = MY_APPLICATION(user_data);
  if (g_strcmp0(property_name, "Category") == 0) {
    return g_variant_new_string("ApplicationStatus");
  }
  if (g_strcmp0(property_name, "Id") == 0) {
    return g_variant_new_string(APPLICATION_ID);
  }
  if (g_strcmp0(property_name, "Title") == 0) {
    return g_variant_new_string(
        self->tray_title != nullptr ? self->tray_title : "Notely");
  }
  if (g_strcmp0(property_name, "Status") == 0) {
    return g_variant_new_string("Active");
  }
  if (g_strcmp0(property_name, "IconName") == 0) {
    return g_variant_new_string("notely");
  }
  if (g_strcmp0(property_name, "Menu") == 0) {
    return g_variant_new_object_path("/MenuBar");
  }
  if (g_strcmp0(property_name, "ItemIsMenu") == 0) {
    return g_variant_new_boolean(FALSE);
  }
  return nullptr;
}

static void handle_menu_method_call(GDBusConnection *connection,
                                    const gchar *sender,
                                    const gchar *object_path,
                                    const gchar *interface_name,
                                    const gchar *method_name,
                                    GVariant *parameters,
                                    GDBusMethodInvocation *invocation,
                                    gpointer user_data) {
  MyApplication *self = MY_APPLICATION(user_data);
  if (g_strcmp0(method_name, "GetLayout") == 0) {
    GVariantBuilder children;
    g_variant_builder_init(&children, G_VARIANT_TYPE("av"));
    g_variant_builder_add(&children, "v",
                          build_menu_item(1, "Open Notely", nullptr));
    g_variant_builder_add(&children, "v",
                          build_menu_item(2, "Sync Now", nullptr));
    g_variant_builder_add(&children, "v",
                          build_menu_item(3, nullptr, "separator"));
    g_variant_builder_add(&children, "v",
                          build_menu_item(4, "Quit Notely", nullptr));

    GVariantBuilder root_props;
    g_variant_builder_init(&root_props, G_VARIANT_TYPE("a{sv}"));
    g_variant_builder_add(&root_props, "{sv}", "children-display",
                          g_variant_new_string("submenu"));

    GVariant *layout =
        g_variant_new("(ia{sv}av)", 0, &root_props, &children);
    g_dbus_method_invocation_return_value(
        invocation, g_variant_new("(u@(ia{sv}av))", self->menu_revision, layout));
    return;
  }

  if (g_strcmp0(method_name, "GetGroupProperties") == 0) {
    GVariantBuilder list;
    g_variant_builder_init(&list, G_VARIANT_TYPE("a(ia{sv})"));
    g_dbus_method_invocation_return_value(invocation,
                                          g_variant_new("(a(ia{sv}))", &list));
    return;
  }

  if (g_strcmp0(method_name, "GetProperty") == 0) {
    g_dbus_method_invocation_return_value(
        invocation, g_variant_new("(v)", g_variant_new_string("")));
    return;
  }

  if (g_strcmp0(method_name, "AboutToShow") == 0) {
    g_dbus_method_invocation_return_value(invocation,
                                          g_variant_new("(b)", FALSE));
    return;
  }

  if (g_strcmp0(method_name, "Event") == 0) {
    gint32 id = 0;
    const gchar *event_id = nullptr;
    g_variant_get(parameters, "(i&s@vu)", &id, &event_id, nullptr, nullptr);
    if (g_strcmp0(event_id, "clicked") == 0) {
      if (id == 1) {
        show_main_window(self);
      } else if (id == 2 && self->tray_channel != nullptr) {
        fl_method_channel_invoke_method(self->tray_channel, "onTraySyncNow",
                                        nullptr, nullptr, nullptr, nullptr);
      } else if (id == 4) {
        trigger_graceful_quit(self);
      }
    }
    g_dbus_method_invocation_return_value(invocation, nullptr);
    return;
  }

  g_dbus_method_invocation_return_dbus_error(
      invocation, "org.freedesktop.DBus.Error.UnknownMethod",
      "Unknown dbusmenu method");
}

static void register_sni_with_watcher(MyApplication *self) {
  if (self->session_bus == nullptr) return;
  const gchar *unique_name = g_dbus_connection_get_unique_name(self->session_bus);
  if (unique_name == nullptr) return;
  g_dbus_connection_call(
      self->session_bus, "org.kde.StatusNotifierWatcher",
      "/StatusNotifierWatcher", "org.kde.StatusNotifierWatcher",
      "RegisterStatusNotifierItem", g_variant_new("(s)", unique_name), nullptr,
      G_DBUS_CALL_FLAGS_NONE, 2000, nullptr, nullptr, nullptr);
}

static void on_sni_watcher_appeared(GDBusConnection *connection,
                                    const gchar *name,
                                    const gchar *name_owner,
                                    gpointer user_data) {
  MyApplication *self = MY_APPLICATION(user_data);
  register_sni_with_watcher(self);
}

static void on_session_bus_ready(GObject *source, GAsyncResult *res,
                                 gpointer user_data) {
  MyApplication *self = MY_APPLICATION(user_data);
  GError *err = nullptr;
  GDBusConnection *bus = g_bus_get_finish(res, &err);
  if (err != nullptr || bus == nullptr) {
    if (err != nullptr) g_error_free(err);
    return;
  }
  self->session_bus = bus;

  static const GDBusInterfaceVTable sni_vtable = {
      handle_sni_method_call, handle_sni_get_property, nullptr, {nullptr}};
  static const GDBusInterfaceVTable menu_vtable = {
      handle_menu_method_call, nullptr, nullptr, {nullptr}};

  GDBusNodeInfo *sni_info =
      g_dbus_node_info_new_for_xml(kSniIntrospectionXml, nullptr);
  GDBusNodeInfo *menu_info =
      g_dbus_node_info_new_for_xml(kMenuIntrospectionXml, nullptr);

  if (sni_info != nullptr && sni_info->interfaces != nullptr) {
    self->sni_reg_id = g_dbus_connection_register_object(
        bus, "/StatusNotifierItem", sni_info->interfaces[0], &sni_vtable, self,
        nullptr, nullptr);
  }
  if (menu_info != nullptr && menu_info->interfaces != nullptr) {
    self->menu_reg_id = g_dbus_connection_register_object(
        bus, "/MenuBar", menu_info->interfaces[0], &menu_vtable, self, nullptr,
        nullptr);
  }

  if (sni_info != nullptr) g_dbus_node_info_unref(sni_info);
  if (menu_info != nullptr) g_dbus_node_info_unref(menu_info);

  self->sni_watch_id = g_bus_watch_name_on_connection(
      bus, "org.kde.StatusNotifierWatcher", G_BUS_NAME_WATCHER_FLAGS_NONE,
      on_sni_watcher_appeared, nullptr, self, nullptr);
  register_sni_with_watcher(self);
}

static gboolean on_window_delete_event(GtkWidget *widget, GdkEvent *event,
                                       gpointer user_data) {
  MyApplication *self = MY_APPLICATION(user_data);
  if (self->keep_in_tray && !self->explicitly_quitting) {
    gtk_widget_hide(widget);
    if (self->tray_channel != nullptr) {
      fl_method_channel_invoke_method(self->tray_channel, "onWindowHiddenToTray",
                                      nullptr, nullptr, nullptr, nullptr);
    }
    return TRUE;
  }
  return FALSE;
}

static void handle_tray_method_call(FlMethodChannel *channel,
                                    FlMethodCall *method_call,
                                    gpointer user_data) {
  MyApplication *self = MY_APPLICATION(user_data);
  const gchar *method = fl_method_call_get_name(method_call);
  FlValue *args = fl_method_call_get_args(method_call);

  if (g_strcmp0(method, "setKeepInTray") == 0) {
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_BOOL) {
      self->keep_in_tray = fl_value_get_bool(args);
    }
    fl_method_call_respond_success(method_call, nullptr, nullptr);
    return;
  }
  if (g_strcmp0(method, "showWindow") == 0) {
    show_main_window(self);
    fl_method_call_respond_success(method_call, nullptr, nullptr);
    return;
  }
  if (g_strcmp0(method, "hideWindow") == 0) {
    if (self->window != nullptr) {
      gtk_widget_hide(GTK_WIDGET(self->window));
    }
    fl_method_call_respond_success(method_call, nullptr, nullptr);
    return;
  }
  if (g_strcmp0(method, "quitNow") == 0) {
    self->explicitly_quitting = TRUE;
    if (self->quit_fallback_source_id != 0) {
      g_source_remove(self->quit_fallback_source_id);
      self->quit_fallback_source_id = 0;
    }
    fl_method_call_respond_success(method_call, nullptr, nullptr);
    g_application_quit(G_APPLICATION(self));
    return;
  }
  if (g_strcmp0(method, "updateTrayStatus") == 0) {
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_STRING) {
      g_free(self->tray_title);
      self->tray_title = g_strdup(fl_value_get_string(args));
      if (self->session_bus != nullptr) {
        g_dbus_connection_emit_signal(
            self->session_bus, nullptr, "/StatusNotifierItem",
            "org.kde.StatusNotifierItem", "NewTitle", nullptr, nullptr);
      }
    }
    fl_method_call_respond_success(method_call, nullptr, nullptr);
    return;
  }
  fl_method_call_respond_not_implemented(method_call, nullptr);
}

// Implements GApplication::activate.
static void my_application_activate(GApplication *application) {
  MyApplication *self = MY_APPLICATION(application);

  GList *windows = gtk_application_get_windows(GTK_APPLICATION(application));
  if (windows) {
    show_main_window(self);
    return;
  }

  GtkWindow *window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->window = window;
  gtk_window_set_title(window, "Notely");
  gtk_window_set_icon_name(window, "notely");
  gtk_window_set_default_size(window, 1280, 720);

  g_signal_connect(window, "delete-event",
                   G_CALLBACK(on_window_delete_event), self);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView *view = fl_view_new(project);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  FlEngine *engine = fl_view_get_engine(view);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->tray_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(engine), "io.notely.app/desktop_tray",
      FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->tray_channel, handle_tray_method_call, self, nullptr);

  g_bus_get(G_BUS_TYPE_SESSION, nullptr, on_session_bus_ready, self);

  if (self->start_minimized) {
    gtk_widget_realize(GTK_WIDGET(window));
    gtk_widget_hide(GTK_WIDGET(window));
  } else {
    gtk_widget_show(GTK_WIDGET(window));
    gtk_widget_grab_focus(GTK_WIDGET(view));
  }
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication *application,
                                                  gchar ***arguments,
                                                  int *exit_status) {
  MyApplication *self = MY_APPLICATION(application);
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);
  if (self->dart_entrypoint_arguments != nullptr) {
    for (int i = 0; self->dart_entrypoint_arguments[i] != nullptr; i++) {
      const gchar *arg = self->dart_entrypoint_arguments[i];
      if (g_strcmp0(arg, "--minimized") == 0 ||
          g_strcmp0(arg, "--background") == 0) {
        self->start_minimized = TRUE;
      }
    }
  }

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return FALSE;
}

// Implements GObject::dispose.
static void my_application_dispose(GObject *object) {
  MyApplication *self = MY_APPLICATION(object);
  if (self->quit_fallback_source_id != 0) {
    g_source_remove(self->quit_fallback_source_id);
    self->quit_fallback_source_id = 0;
  }
  if (self->sni_watch_id != 0) {
    g_bus_unwatch_name(self->sni_watch_id);
    self->sni_watch_id = 0;
  }
  if (self->session_bus != nullptr) {
    if (self->sni_reg_id != 0) {
      g_dbus_connection_unregister_object(self->session_bus, self->sni_reg_id);
      self->sni_reg_id = 0;
    }
    if (self->menu_reg_id != 0) {
      g_dbus_connection_unregister_object(self->session_bus, self->menu_reg_id);
      self->menu_reg_id = 0;
    }
    g_clear_object(&self->session_bus);
  }
  g_clear_object(&self->tray_channel);
  g_clear_pointer(&self->tray_title, g_free);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass *klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication *self) {
  self->keep_in_tray = TRUE;
  self->explicitly_quitting = FALSE;
  self->start_minimized = FALSE;
  self->menu_revision = 1;
  self->tray_title = g_strdup("Notely");
}

MyApplication *my_application_new() {
  // Make the X11 WM_CLASS / Wayland app-id match notely.desktop (StartupWMClass).
  g_set_prgname(APPLICATION_ID);
  return MY_APPLICATION(g_object_new(
      my_application_get_type(), "application-id", APPLICATION_ID, "flags",
      G_APPLICATION_HANDLES_COMMAND_LINE | G_APPLICATION_HANDLES_OPEN,
      nullptr));
}
