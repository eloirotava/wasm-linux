// O Firefox usa dlsym(RTLD_DEFAULT, …) para saber se o GTK instalado tem uma
// função. Aqui o GTK está dentro do programa, e a resposta é esta tabela. As do
// Wayland faltam de propósito: esta compilação só fala X11.
#include <dlfcn.h>
#include <string.h>
#include <gio/gunixfdlist.h>
#include <gdk/gdkx.h>
#include <gtk/gtk.h>

extern "C" {
// A cairo do GTK, com o nome que isolar.py deu a ela.
void gtk__cairo_surface_set_device_scale(cairo_surface_t*, double, double);
int FT_Get_MM_Var(void*, void**);
int FT_Done_MM_Var(void*, void*);
int FT_Get_Var_Design_Coordinates(void*, unsigned, long*);
int FT_Set_Var_Design_Coordinates(void*, unsigned, long*);

void* dlsym(void* __restrict, const char* __restrict aNome) {
#define F(nome) {#nome, reinterpret_cast<void*>(nome)}
  static const struct {
    const char* mNome;
    void* mFuncao;
  } kFuncoes[] = {
      F(FT_Done_MM_Var),
      F(FT_Get_MM_Var),
      F(FT_Get_Var_Design_Coordinates),
      F(FT_Set_Var_Design_Coordinates),
      F(g_log_set_writer_func),
      F(g_log_writer_default),
      F(g_unix_fd_list_append),
      F(g_unix_fd_list_new),
      F(g_unix_fd_list_new_from_array),
      F(gdk_device_get_seat),
      F(gdk_display_get_monitor),
      F(gdk_display_get_monitor_at_window),
      F(gdk_event_is_scroll_stop_event),
      F(gdk_monitor_get_refresh_rate),
      F(gdk_seat_ungrab),
      F(gdk_window_fullscreen_on_monitor),
      F(gdk_window_move_to_rect),
      F(gdk_x11_display_get_type),
      F(gtk_drag_cancel),
      F(gtk_file_filter_to_gvariant),
      F(gtk_menu_popup_at_rect),
      F(gtk_paper_size_new_from_ipp),
      F(gtk_settings_reset_property),
      F(gtk_style_context_set_scale),
      F(gtk_style_context_to_string),
      F(gtk_widget_class_get_css_name),
      F(gtk_widget_path_iter_get_object_name),
      F(gtk_widget_path_iter_set_object_name),
      F(gtk_widget_path_to_string),
      {"cairo_surface_set_device_scale",
       reinterpret_cast<void*>(gtk__cairo_surface_set_device_scale)},
  };
#undef F
  for (const auto& f : kFuncoes) {
    if (!strcmp(f.mNome, aNome)) {
      return f.mFuncao;
    }
  }
  return nullptr;
}
}
