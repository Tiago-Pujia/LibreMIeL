#include "my_application.h"

#include <flutter_linux/flutter_linux.h>

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  GtkWindow* main_window;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

static gboolean has_minimized_arg(char** args) {
  if (args == nullptr) {
    return FALSE;
  }
  for (char** arg = args; *arg != nullptr; ++arg) {
    if (g_strcmp0(*arg, "--minimized") == 0 ||
        g_strcmp0(*arg, "--hidden") == 0) {
      return TRUE;
    }
  }
  return FALSE;
}

static void on_main_window_destroy(GtkWidget* widget, gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  if (GTK_WIDGET(self->main_window) == widget) {
    self->main_window = nullptr;
  }
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  g_set_prgname(APPLICATION_ID);

  // Single-instance guard: if a window already exists (including when hidden in
  // the system tray after closing or starting with --minimized), bring it back
  // instead of creating a duplicate window or process.
  GtkWindow* existing_window = self->main_window;
  if (existing_window == nullptr) {
    GList* windows = gtk_application_get_windows(GTK_APPLICATION(application));
    if (windows != nullptr) {
      existing_window = GTK_WINDOW(windows->data);
    }
  }
  if (existing_window != nullptr) {
    gtk_widget_show(GTK_WIDGET(existing_window));
    gtk_window_deiconify(existing_window);
    gtk_window_present(existing_window);
    return;
  }

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->main_window = window;
  g_signal_connect(window, "destroy", G_CALLBACK(on_main_window_destroy), self);
  gtk_window_set_default_size(window, 1280, 720);

  // If you want to use a header bar, uncomment the following lines.
  // Header bars are commonly used in GNOME based desktop environments and
  // allow additional widgets to be added to the title bar.
  // See https://docs.gtk.org/gtk3/class.HeaderBar.html
  // GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
  // gtk_widget_show(GTK_WIDGET(header_bar));
  // gtk_header_bar_set_show_close_button(header_bar, TRUE);
  // gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));

  gtk_window_set_title(window, "LibreMIeL");
  gtk_window_set_default_icon_name(APPLICATION_ID);

  // Load bundled circular icon directly so KDE Plasma / Kubuntu and X11/Wayland
  // taskbars always display the window icon even before icon-theme cache refresh.
  g_autofree gchar* exe_path = g_file_read_link("/proc/self/exe", nullptr);
  if (exe_path != nullptr) {
    g_autofree gchar* exe_dir = g_path_get_dirname(exe_path);
    g_autofree gchar* bundled_icon = g_build_filename(
        exe_dir, "data", "flutter_assets", "assets", "icons", "libremiel.png",
        nullptr);
    if (g_file_test(bundled_icon, G_FILE_TEST_EXISTS)) {
      gtk_window_set_icon_from_file(window, bundled_icon, nullptr);
      gtk_window_set_default_icon_from_file(bundled_icon, nullptr);
    } else if (g_file_test("/usr/share/pixmaps/libremiel.png",
                           G_FILE_TEST_EXISTS)) {
      gtk_window_set_icon_from_file(window, "/usr/share/pixmaps/libremiel.png",
                                    nullptr);
      gtk_window_set_default_icon_from_file("/usr/share/pixmaps/libremiel.png",
                                            nullptr);
    }
  }

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  gboolean start_minimized = has_minimized_arg(self->dart_entrypoint_arguments);

  // Show the window when Flutter renders, unless starting minimized in system tray.
  // Requires the view to be realized so we can start rendering.
  if (!start_minimized) {
    g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                             self);
  }
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  // If another instance is already running, forward activation to it (unless
  // invoked silently with --minimized/--hidden) and exit cleanly.
  if (g_application_get_is_remote(application)) {
    if (!has_minimized_arg(self->dart_entrypoint_arguments)) {
      g_application_activate(application);
    }
    *exit_status = 0;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
  // gtk_init() inside parent startup resets prgname to argv[0] ("libremiel");
  // restore APPLICATION_ID so Wayland xdg_toplevel app_id matches the .desktop file.
  g_set_prgname(APPLICATION_ID);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {
  self->main_window = nullptr;
}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

#if GLIB_CHECK_VERSION(2, 74, 0)
  const GApplicationFlags app_flags = G_APPLICATION_DEFAULT_FLAGS;
#else
  const GApplicationFlags app_flags = G_APPLICATION_FLAGS_NONE;
#endif

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     app_flags, nullptr));
}
