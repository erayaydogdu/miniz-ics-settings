import CGtk
import Foundation

// The few pieces that connect Swift to GTK. Everything here runs on the main thread.

typealias W = UnsafeMutablePointer<GtkWidget>
typealias Raw = UnsafeMutableRawPointer

/// Same name as Apple's, so Store.swift can be shared. Any change asks for one screen update.
protocol ObservableObject: AnyObject {}
@propertyWrapper struct Published<Value> {
    private var value: Value
    init(wrappedValue: Value) { value = wrappedValue }
    var wrappedValue: Value { get { value } set { value = newValue; storeChanged() } }
}
nonisolated(unsafe) var onStoreChange: (() -> Void)?
nonisolated(unsafe) private var updateWaiting = false
private func storeChanged() {
    guard onStoreChange != nil, !updateWaiting else { return }
    updateWaiting = true
    later { updateWaiting = false; onStoreChange?() }
}

typealias Action = @MainActor () -> Void
private final class Handler { let run: @MainActor (Raw?) -> Void; init(_ r: @escaping @MainActor (Raw?) -> Void) { run = r } }
private func keep(_ f: @escaping @MainActor (Raw?) -> Void) -> Raw { Unmanaged.passRetained(Handler(f)).toOpaque() }
private func call(_ data: Raw?, _ arg: Raw? = nil) { let h = Unmanaged<Handler>.fromOpaque(data!).takeUnretainedValue(); MainActor.assumeIsolated { h.run(arg) } }
private func drop(_ data: Raw?) { Unmanaged<Handler>.fromOpaque(data!).release() }

func on(_ o: Raw, _ signal: String, _ f: @escaping Action) { ui_connect(o, signal, { _, d in call(d) }, keep { _ in f() }, { d, _ in drop(d) }) }
/// A drop-down list got another choice. (Its signal passes an extra value, so `on` must not be used.)
func onChoice(_ d: W, _ f: @escaping Action) { onArg(d, "notify::selected") { _ in f() } }
/// For signals that pass one value, such as the chosen row or the answer to a question.
func onArg(_ o: Raw, _ signal: String, _ f: @escaping @MainActor (Raw?) -> Void) { ui_connect_arg(o, signal, { _, a, d in call(d, a) }, keep(f), { d, _ in drop(d) }) }
func later(_ f: @escaping Action) { g_idle_add_full(G_PRIORITY_DEFAULT_IDLE, { d in call(d); return 0 }, keep { _ in f() }, { d in drop(d) }) }
func after(_ ms: UInt32, _ f: @escaping Action) { g_timeout_add_full(G_PRIORITY_DEFAULT, ms, { d in call(d); return 0 }, keep { _ in f() }, { d in drop(d) }) }
func every(_ ms: UInt32, _ f: @escaping Action) { g_timeout_add_full(G_PRIORITY_DEFAULT, ms, { d in call(d); return 1 }, keep { _ in f() }, { d in drop(d) }) }
func shortcut(_ w: W, _ keys: String, _ f: @escaping Action) { ui_shortcut(w, keys, { _, _, d in call(d); return 1 }, keep { _ in f() }) }
func chooseFile(_ w: W, _ title: String, saveAs name: String? = nil, _ f: @escaping @MainActor (URL) -> Void) {
    ui_file(w, title, name, { path, d in
        if let path { call(d, Raw(mutating: path)) }
        drop(d)
    }, keep { p in f(URL(fileURLWithPath: String(cString: p!.assumingMemoryBound(to: CChar.self)))) })
}

// Swift's own background work hands results back through the main queue. GTK has to empty that queue.
@_silgen_name("_dispatch_get_main_queue_handle_4CF") private func mainQueueHandle() -> Int32
@_silgen_name("_dispatch_main_queue_callback_4CF") private func emptyMainQueue(_ message: Raw?)
func connectMainQueue() { g_unix_fd_add(mainQueueHandle(), G_IO_IN, { fd, _, _ in var n: UInt64 = 0; _ = read(fd, &n, 8); emptyMainQueue(nil); return 1 }, nil) }

func box(vertical: Bool = true, _ spacing: Int32 = 0, _ children: [W] = []) -> W { let b = ui_box(vertical ? 1 : 0, spacing)!; children.forEach { ui_box_append(b, $0) }; return b }
func label(_ text: String, _ css: String..., wrap: Bool = false) -> W {
    let l = ui_label(text)!
    css.forEach { gtk_widget_add_css_class(l, $0) }
    if wrap { ui_label_wrap(l) }
    return l
}
/// **bold** and [text](address), as in the Mac app's texts.
func richText(_ text: String, _ css: String...) -> W {
    var t = text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    t = t.replacingOccurrences(of: #"\*\*(.+?)\*\*"#, with: "<b>$1</b>", options: .regularExpression)
    t = t.replacingOccurrences(of: #"\[(.+?)\]\((.+?)\)"#, with: "<a href=\"$2\">$1</a>", options: .regularExpression)
    let l = label("", wrap: true); ui_label_markup(l, t); css.forEach { gtk_widget_add_css_class(l, $0) }
    return l
}
func button(_ text: String, _ css: String..., tip: String? = nil, _ f: @escaping Action) -> W {
    let b = gtk_button_new_with_label(text)!
    css.forEach { gtk_widget_add_css_class(b, $0) }
    if let tip { gtk_widget_set_tooltip_text(b, tip) }
    on(b, "clicked", f)
    return b
}
func gap() -> W { let g = box(); gtk_widget_set_hexpand(g, 1); return g }
func icon(_ name: String, _ css: String...) -> W { let i = gtk_image_new_from_icon_name(name)!; css.forEach { gtk_widget_add_css_class(i, $0) }; return i }
func dot(_ css: String, tip: String? = nil) -> W {
    let d = box(); gtk_widget_add_css_class(d, "dot"); gtk_widget_add_css_class(d, css)
    gtk_widget_set_valign(d, GTK_ALIGN_CENTER)
    if let tip { gtk_widget_set_tooltip_text(d, tip) }
    return d
}
/// A button that opens a list of actions.
func menu(_ text: String?, icon: String? = nil, _ items: [(String, Action)]) -> W {
    let list = box()
    for (name, run) in items {
        let b = gtk_button_new_with_label(name)!
        gtk_widget_add_css_class(b, "flat"); ui_button_left(b)
        on(b, "clicked") { ui_menu_close(b); run() }
        ui_box_append(list, b)
    }
    let m = ui_menu_button(text, icon, list)!
    gtk_widget_set_valign(m, GTK_ALIGN_CENTER)
    return m
}

final class Drawing {
    let draw: (W, OpaquePointer, Double, Double) -> Void
    init(_ d: @escaping (W, OpaquePointer, Double, Double) -> Void) { draw = d }
    func area(height: Int32) -> W {
        ui_drawing(height, { a, c, w, h, d in
            Unmanaged<Drawing>.fromOpaque(d!).takeUnretainedValue().draw(UnsafeMutableRawPointer(a!).assumingMemoryBound(to: GtkWidget.self), c!, Double(w), Double(h))
        }, Unmanaged.passRetained(self).toOpaque(), { Unmanaged<Drawing>.fromOpaque($0!).release() })
    }
}
