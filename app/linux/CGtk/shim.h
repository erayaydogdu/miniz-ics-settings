// Small helpers for GTK calls that Swift cannot make directly (casts, macros and callbacks).
#pragma once
#include <adwaita.h>
#include <glib-unix.h>

typedef void (*UiFn)(void *obj, void *data);
typedef void (*UiArgFn)(void *obj, void *arg, void *data);
typedef void (*UiDrawFn)(GtkDrawingArea *area, cairo_t *c, int w, int h, void *data);
typedef void (*UiPathFn)(const char *path, void *data);

static inline void ui_connect(void *o, const char *signal, UiFn f, void *d, GClosureNotify free) { g_signal_connect_data(o, signal, G_CALLBACK(f), d, free, 0); }
static inline void ui_connect_arg(void *o, const char *signal, UiArgFn f, void *d, GClosureNotify free) { g_signal_connect_data(o, signal, G_CALLBACK(f), d, free, 0); }

// Boxes and text
static inline GtkWidget *ui_box(int vertical, int spacing) { return gtk_box_new(vertical ? GTK_ORIENTATION_VERTICAL : GTK_ORIENTATION_HORIZONTAL, spacing); }
static inline void ui_box_append(GtkWidget *b, GtkWidget *c) { gtk_box_append(GTK_BOX(b), c); }
static inline void ui_box_equal(GtkWidget *b) { gtk_box_set_homogeneous(GTK_BOX(b), TRUE); }
static inline void ui_box_clear(GtkWidget *b) { GtkWidget *c; while ((c = gtk_widget_get_first_child(b))) gtk_box_remove(GTK_BOX(b), c); }
static inline void ui_margin(GtkWidget *w, int m) { gtk_widget_set_margin_top(w, m); gtk_widget_set_margin_bottom(w, m); gtk_widget_set_margin_start(w, m); gtk_widget_set_margin_end(w, m); }
static inline GtkWidget *ui_label(const char *t) { GtkWidget *l = gtk_label_new(t); gtk_label_set_xalign(GTK_LABEL(l), 0); return l; }
static inline void ui_label_text(GtkWidget *l, const char *t) { gtk_label_set_text(GTK_LABEL(l), t); }
static inline void ui_label_markup(GtkWidget *l, const char *t) { gtk_label_set_markup(GTK_LABEL(l), t); }
static inline void ui_label_wrap(GtkWidget *l) { gtk_label_set_wrap(GTK_LABEL(l), TRUE); gtk_label_set_wrap_mode(GTK_LABEL(l), PANGO_WRAP_WORD_CHAR); }
static inline void ui_label_lines(GtkWidget *l, int n) { gtk_label_set_ellipsize(GTK_LABEL(l), PANGO_ELLIPSIZE_END); gtk_label_set_lines(GTK_LABEL(l), n); }
static inline void ui_label_center(GtkWidget *l) { gtk_label_set_justify(GTK_LABEL(l), GTK_JUSTIFY_CENTER); gtk_label_set_xalign(GTK_LABEL(l), 0.5); }
static inline void ui_label_width(GtkWidget *l, int chars, int max, float x) { gtk_label_set_width_chars(GTK_LABEL(l), chars); gtk_label_set_max_width_chars(GTK_LABEL(l), max); gtk_label_set_xalign(GTK_LABEL(l), x); }
static inline void ui_label_selectable(GtkWidget *l) { gtk_label_set_selectable(GTK_LABEL(l), TRUE); }
static inline void ui_name(GtkWidget *w, const char *name) { gtk_accessible_update_property(GTK_ACCESSIBLE(w), GTK_ACCESSIBLE_PROPERTY_LABEL, name, -1); }

// Buttons and pop-ups
static inline void ui_button_text(GtkWidget *b, const char *t) { gtk_button_set_label(GTK_BUTTON(b), t); }
static inline void ui_button_left(GtkWidget *b) { GtkWidget *c = gtk_button_get_child(GTK_BUTTON(b)); if (GTK_IS_LABEL(c)) gtk_label_set_xalign(GTK_LABEL(c), 0); }
static inline GtkWidget *ui_menu_button(const char *text, const char *icon, GtkWidget *content) {
  GtkWidget *b = gtk_menu_button_new(), *p = gtk_popover_new();
  if (text) gtk_menu_button_set_label(GTK_MENU_BUTTON(b), text);
  if (icon) { gtk_menu_button_set_icon_name(GTK_MENU_BUTTON(b), icon); gtk_menu_button_set_has_frame(GTK_MENU_BUTTON(b), FALSE); }
  gtk_popover_set_child(GTK_POPOVER(p), content);
  gtk_menu_button_set_popover(GTK_MENU_BUTTON(b), p);
  return b;
}
/// Only the text, without a frame or an arrow.
static inline void ui_menu_plain(GtkWidget *b) { GtkWidget *l = gtk_label_new(gtk_menu_button_get_label(GTK_MENU_BUTTON(b))); gtk_menu_button_set_child(GTK_MENU_BUTTON(b), l); gtk_menu_button_set_has_frame(GTK_MENU_BUTTON(b), FALSE); }
static inline void ui_menu_close(GtkWidget *inside) { GtkWidget *p = gtk_widget_get_ancestor(inside, GTK_TYPE_POPOVER); if (p) gtk_popover_popdown(GTK_POPOVER(p)); }

// Number and choice controls. Scrolling the page must never change a value.
static inline void ui_no_scroll(GtkWidget *w) {
  GListModel *m = gtk_widget_observe_controllers(w);
  for (guint i = 0; i < g_list_model_get_n_items(m); i++) {
    GtkEventController *c = g_list_model_get_item(m, i);
    if (GTK_IS_EVENT_CONTROLLER_SCROLL(c)) gtk_event_controller_set_propagation_phase(c, GTK_PHASE_NONE);
    g_object_unref(c);
  }
  g_object_unref(m);
}
static inline GtkWidget *ui_scale(double lo, double hi) { GtkWidget *s = gtk_scale_new_with_range(GTK_ORIENTATION_HORIZONTAL, lo, hi, 1); gtk_scale_set_draw_value(GTK_SCALE(s), FALSE); gtk_range_set_round_digits(GTK_RANGE(s), 0); ui_no_scroll(s); return s; }
static inline double ui_scale_get(GtkWidget *s) { return gtk_range_get_value(GTK_RANGE(s)); }
static inline void ui_scale_set(GtkWidget *s, double v) { gtk_range_set_value(GTK_RANGE(s), v); }
static inline GtkWidget *ui_choice(void) { return gtk_drop_down_new(G_LIST_MODEL(gtk_string_list_new(NULL)), NULL); }
static inline void ui_choice_add(GtkWidget *d, const char *t) { gtk_string_list_append(GTK_STRING_LIST(gtk_drop_down_get_model(GTK_DROP_DOWN(d))), t); }
static inline int ui_choice_get(GtkWidget *d) { return (int)gtk_drop_down_get_selected(GTK_DROP_DOWN(d)); }
static inline void ui_choice_set(GtkWidget *d, int i) { gtk_drop_down_set_selected(GTK_DROP_DOWN(d), i); }
static inline GtkWidget *ui_check(const char *t, int on) { GtkWidget *c = gtk_check_button_new_with_label(t); gtk_check_button_set_active(GTK_CHECK_BUTTON(c), on); return c; }
static inline int ui_check_get(GtkWidget *c) { return gtk_check_button_get_active(GTK_CHECK_BUTTON(c)); }
static inline GtkWidget *ui_entry(const char *text, const char *hint) { GtkWidget *e = gtk_entry_new(); gtk_entry_set_placeholder_text(GTK_ENTRY(e), hint); gtk_editable_set_text(GTK_EDITABLE(e), text); gtk_entry_set_activates_default(GTK_ENTRY(e), TRUE); return e; }
static inline const char *ui_entry_get(GtkWidget *e) { return gtk_editable_get_text(GTK_EDITABLE(e)); }
static inline void ui_entry_set(GtkWidget *e, const char *t) { gtk_editable_set_text(GTK_EDITABLE(e), t); }

// Lists, scrolling, folding
static inline void ui_list_append(GtkWidget *l, GtkWidget *row) { gtk_list_box_append(GTK_LIST_BOX(l), row); }
static inline void ui_list_clear(GtkWidget *l) { gtk_list_box_remove_all(GTK_LIST_BOX(l)); }
static inline GtkWidget *ui_row(GtkWidget *child, int selectable) { GtkWidget *r = gtk_list_box_row_new(); gtk_list_box_row_set_child(GTK_LIST_BOX_ROW(r), child); gtk_list_box_row_set_selectable(GTK_LIST_BOX_ROW(r), selectable); gtk_list_box_row_set_activatable(GTK_LIST_BOX_ROW(r), selectable); return r; }
static inline int ui_row_index(void *r) { return r ? gtk_list_box_row_get_index(GTK_LIST_BOX_ROW(r)) : -1; }
static inline void ui_list_select(GtkWidget *l, int i) { gtk_list_box_select_row(GTK_LIST_BOX(l), i < 0 ? NULL : gtk_list_box_get_row_at_index(GTK_LIST_BOX(l), i)); }
static inline GtkWidget *ui_scroll(GtkWidget *child, int horizontal) { GtkWidget *s = gtk_scrolled_window_new(); gtk_scrolled_window_set_policy(GTK_SCROLLED_WINDOW(s), horizontal ? GTK_POLICY_AUTOMATIC : GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC); gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(s), child); return s; }
static inline void ui_scroll_fit(GtkWidget *s, int max) { gtk_scrolled_window_set_propagate_natural_height(GTK_SCROLLED_WINDOW(s), TRUE); gtk_scrolled_window_set_max_content_height(GTK_SCROLLED_WINDOW(s), max); }
static inline GtkWidget *ui_expander(const char *t, GtkWidget *child) { GtkWidget *e = gtk_expander_new(t); gtk_expander_set_child(GTK_EXPANDER(e), child); return e; }
static inline void ui_grid_put(GtkWidget *g, GtkWidget *c, int x, int y) { gtk_grid_attach(GTK_GRID(g), c, x, y, 1, 1); }
static inline void ui_grid_gaps(GtkWidget *g, int x, int y) { gtk_grid_set_column_spacing(GTK_GRID(g), x); gtk_grid_set_row_spacing(GTK_GRID(g), y); }

// Drawing
static inline GtkWidget *ui_drawing(int h, UiDrawFn f, void *d, GDestroyNotify free) { GtkWidget *a = gtk_drawing_area_new(); gtk_drawing_area_set_content_height(GTK_DRAWING_AREA(a), h); gtk_drawing_area_set_draw_func(GTK_DRAWING_AREA(a), f, d, free); return a; }
static inline GdkRGBA ui_color(GtkWidget *w) { GdkRGBA c; gtk_widget_get_color(w, &c); return c; }
static inline GdkRGBA ui_accent(void) { return (GdkRGBA){ 0.208f, 0.518f, 0.894f, 1 }; }   // #3584e4
static inline PangoLayout *ui_layout(GtkWidget *w, const char *t, int *width, int *height) {
  PangoLayout *l = gtk_widget_create_pango_layout(w, t);
  PangoFontDescription *f = pango_font_description_copy(pango_context_get_font_description(pango_layout_get_context(l)));
  pango_font_description_set_absolute_size(f, 11 * PANGO_SCALE);
  pango_layout_set_font_description(l, f); pango_font_description_free(f);
  pango_layout_get_pixel_size(l, width, height);
  return l;
}
static inline void ui_layout_free(PangoLayout *l) { g_object_unref(l); }

// Windows
static inline GtkWidget *ui_window(void *app, const char *title, int w, int h) {
  GtkWidget *win = app ? adw_application_window_new(GTK_APPLICATION(app)) : adw_window_new();
  gtk_window_set_title(GTK_WINDOW(win), title); gtk_window_set_default_size(GTK_WINDOW(win), w, h);
  return win;
}
static inline void ui_window_content(GtkWidget *w, GtkWidget *c) { if (ADW_IS_APPLICATION_WINDOW(w)) adw_application_window_set_content(ADW_APPLICATION_WINDOW(w), c); else adw_window_set_content(ADW_WINDOW(w), c); }
static inline void ui_window_present(GtkWidget *w) { gtk_window_present(GTK_WINDOW(w)); }
static inline void ui_window_close(GtkWidget *w) { gtk_window_close(GTK_WINDOW(w)); }
static inline void ui_window_hide_on_close(GtkWidget *w) { gtk_window_set_hide_on_close(GTK_WINDOW(w), TRUE); }
static inline GtkWidget *ui_page(GtkWidget *header, GtkWidget *content, GtkWidget *footer) {
  GtkWidget *t = adw_toolbar_view_new();
  adw_toolbar_view_add_top_bar(ADW_TOOLBAR_VIEW(t), header);
  adw_toolbar_view_set_content(ADW_TOOLBAR_VIEW(t), content);
  if (footer) { adw_toolbar_view_add_bottom_bar(ADW_TOOLBAR_VIEW(t), footer); adw_toolbar_view_set_bottom_bar_style(ADW_TOOLBAR_VIEW(t), ADW_TOOLBAR_RAISED_BORDER); }
  return t;
}
static inline void ui_header_start(GtkWidget *h, GtkWidget *w) { adw_header_bar_pack_start(ADW_HEADER_BAR(h), w); }
static inline void ui_header_end(GtkWidget *h, GtkWidget *w) { adw_header_bar_pack_end(ADW_HEADER_BAR(h), w); }
static inline void ui_header_no_title(GtkWidget *h) { adw_header_bar_set_show_title(ADW_HEADER_BAR(h), FALSE); }
static inline GtkWidget *ui_split(GtkWidget *side, const char *side_title, GtkWidget *main, const char *main_title) {
  GtkWidget *s = adw_navigation_split_view_new();
  adw_navigation_split_view_set_sidebar(ADW_NAVIGATION_SPLIT_VIEW(s), adw_navigation_page_new(side, side_title));
  adw_navigation_split_view_set_content(ADW_NAVIGATION_SPLIT_VIEW(s), adw_navigation_page_new(main, main_title));
  adw_navigation_split_view_set_min_sidebar_width(ADW_NAVIGATION_SPLIT_VIEW(s), 220);
  adw_navigation_split_view_set_max_sidebar_width(ADW_NAVIGATION_SPLIT_VIEW(s), 270);
  return s;
}
static inline void ui_shortcut(GtkWidget *w, const char *keys, GtkShortcutFunc f, void *d) {
  GtkEventController *c = gtk_shortcut_controller_new();
  gtk_shortcut_controller_set_scope(GTK_SHORTCUT_CONTROLLER(c), GTK_SHORTCUT_SCOPE_GLOBAL);
  gtk_shortcut_controller_add_shortcut(GTK_SHORTCUT_CONTROLLER(c), gtk_shortcut_new(gtk_shortcut_trigger_parse_string(keys), gtk_callback_action_new(f, d, NULL)));
  gtk_widget_add_controller(w, c);
}
static inline void ui_css(const char *css) {
  GtkCssProvider *p = gtk_css_provider_new(); gtk_css_provider_load_from_string(p, css);
  gtk_style_context_add_provider_for_display(gdk_display_get_default(), GTK_STYLE_PROVIDER(p), GTK_STYLE_PROVIDER_PRIORITY_APPLICATION); g_object_unref(p);
}

// Questions
static inline void *ui_dialog(const char *title, const char *body, GtkWidget *extra) {
  AdwDialog *d = adw_alert_dialog_new(title, body);
  if (extra) adw_alert_dialog_set_extra_child(ADW_ALERT_DIALOG(d), extra);
  return d;
}
static inline void ui_dialog_answer(void *d, const char *id, const char *text, int style) {   // 0 plain, 1 main, 2 destructive
  adw_alert_dialog_add_response(ADW_ALERT_DIALOG(d), id, text);
  if (style) adw_alert_dialog_set_response_appearance(ADW_ALERT_DIALOG(d), id, style == 1 ? ADW_RESPONSE_SUGGESTED : ADW_RESPONSE_DESTRUCTIVE);
}
static inline void ui_dialog_default(void *d, const char *id, const char *close) { if (id) adw_alert_dialog_set_default_response(ADW_ALERT_DIALOG(d), id); adw_alert_dialog_set_close_response(ADW_ALERT_DIALOG(d), close); }
static inline void ui_dialog_enable(void *d, const char *id, int on) { adw_alert_dialog_set_response_enabled(ADW_ALERT_DIALOG(d), id, on); }
static inline void ui_dialog_wide(void *d) { adw_alert_dialog_set_prefer_wide_layout(ADW_ALERT_DIALOG(d), TRUE); }
static inline void ui_dialog_show(void *d, GtkWidget *parent) { adw_dialog_present(ADW_DIALOG(d), parent); }
static inline void ui_dialog_close(void *d) { adw_dialog_force_close(ADW_DIALOG(d)); }

// Files
typedef struct { UiPathFn f; void *data; int save; } UiFileJob;
static void ui_file_done(GObject *o, GAsyncResult *r, void *data) {
  UiFileJob *j = data;
  GFile *f = j->save ? gtk_file_dialog_save_finish(GTK_FILE_DIALOG(o), r, NULL) : gtk_file_dialog_open_finish(GTK_FILE_DIALOG(o), r, NULL);
  char *p = f ? g_file_get_path(f) : NULL;
  j->f(p, j->data);
  g_free(p); if (f) g_object_unref(f); g_free(j);
}
static inline void ui_file(GtkWidget *win, const char *title, const char *name, UiPathFn f, void *data) {   // with a name: save, without: open
  GtkFileDialog *d = gtk_file_dialog_new(); gtk_file_dialog_set_title(d, title);
  UiFileJob *j = g_new(UiFileJob, 1); j->f = f; j->data = data; j->save = name != NULL;
  GtkFileFilter *json = gtk_file_filter_new(); gtk_file_filter_set_name(json, "Mini-Z setups (*.json)"); gtk_file_filter_add_suffix(json, "json");
  gtk_file_dialog_set_default_filter(d, json); g_object_unref(json);
  if (name) { gtk_file_dialog_set_initial_name(d, name); gtk_file_dialog_save(d, GTK_WINDOW(win), NULL, ui_file_done, j); }
  else gtk_file_dialog_open(d, GTK_WINDOW(win), NULL, ui_file_done, j);
  g_object_unref(d);
}
static inline void ui_show_folder(GtkWidget *win, const char *path, int of_file) {
  GFile *f = g_file_new_for_path(path); GtkFileLauncher *l = gtk_file_launcher_new(f);
  if (of_file) gtk_file_launcher_open_containing_folder(l, GTK_WINDOW(win), NULL, NULL, NULL); else gtk_file_launcher_launch(l, GTK_WINDOW(win), NULL, NULL, NULL);
  g_object_unref(l); g_object_unref(f);
}

// Program
static inline void *ui_app(const char *id) { return adw_application_new(id, G_APPLICATION_DEFAULT_FLAGS); }
static inline int ui_app_run(void *app) { return g_application_run(G_APPLICATION(app), 0, NULL); }
static inline void ui_app_quit(void *app) { g_application_quit(G_APPLICATION(app)); }
static inline int ui_save_png(GtkWidget *w, const char *path) {   // for tests: a picture of the window
  int width = gtk_widget_get_width(w), height = gtk_widget_get_height(w);
  GdkPaintable *p = gtk_widget_paintable_new(w);
  for (int i = 0; i < 100 && gdk_paintable_get_intrinsic_width(p) == 0; i++) { gtk_widget_queue_draw(w); g_main_context_iteration(NULL, FALSE); g_usleep(5000); }
  GtkSnapshot *s = gtk_snapshot_new();
  gdk_paintable_snapshot(p, s, width, height);
  GskRenderNode *n = gtk_snapshot_free_to_node(s);
  if (!n) { g_object_unref(p); return 0; }
  GdkTexture *t = gsk_renderer_render_texture(gtk_native_get_renderer(gtk_widget_get_native(w)), n, NULL);
  int ok = gdk_texture_save_to_png(t, path);
  g_object_unref(t); gsk_render_node_unref(n); g_object_unref(p);
  return ok;
}

// For tests: find and press what is on the screen
static inline const char *ui_text_of(GtkWidget *w) { return GTK_IS_BUTTON(w) ? gtk_button_get_label(GTK_BUTTON(w)) : GTK_IS_LABEL(w) ? gtk_label_get_text(GTK_LABEL(w)) : GTK_IS_MENU_BUTTON(w) ? gtk_menu_button_get_label(GTK_MENU_BUTTON(w)) : NULL; }
static inline int ui_is_button(GtkWidget *w) { return GTK_IS_BUTTON(w); }
static inline int ui_is_choice(GtkWidget *w) { return GTK_IS_DROP_DOWN(w); }
static inline int ui_is_scale(GtkWidget *w) { return GTK_IS_SCALE(w); }
static inline int ui_is_entry(GtkWidget *w) { return GTK_IS_ENTRY(w); }
static inline void ui_click(GtkWidget *w) { g_signal_emit_by_name(w, "clicked"); }
static inline void ui_menu_open(GtkWidget *w) { gtk_menu_button_popup(GTK_MENU_BUTTON(w)); }
