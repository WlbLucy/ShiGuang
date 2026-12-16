import SwiftUI
import ImageIO
import UniformTypeIdentifiers

let defaults = UserDefaults.standard
let cache = NSCache<NSString,NSImage>()
let queue: OperationQueue = {
    let q = OperationQueue()
    q.maxConcurrentOperationCount = 3
    return q
}()
func decode(_ url: URL, _ size: Int) -> NSImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
          let cg = CGImageSourceCreateThumbnailAtIndex(source,0,[
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceShouldCacheImmediately:true,
            kCGImageSourceThumbnailMaxPixelSize:size
          ] as CFDictionary) else { return nil }
    return NSImage(cgImage:cg,size:.zero)
}
struct Photo: View {
    let url: URL
    let size: Int
    @State var picture: NSImage?
    @State var failed = false
    @State var job: BlockOperation?
    var body: some View {
        Group {
            if let picture { Image(nsImage:picture).resizable() }
            else if failed { Image(systemName:"exclamationmark.triangle").help("无法读取照片") }
            else { ProgressView().controlSize(.small) }
        }.onAppear {
            let key = "\(size):\(url.path)" as NSString
            if let hit = cache.object(forKey:key) { picture = hit; return }
            let op = BlockOperation {
                let result = decode(url,size)
                DispatchQueue.main.async {
                    if let result { cache.setObject(result,forKey:key,cost:size*size*4) }
                    picture = result
                    failed = result == nil
                }
            }
            job = op
            op.queuePriority = size > 200 ? .veryHigh : .normal
            queue.addOperation(op)
        }.onDisappear { job?.cancel() }
    }
}
final class Album: ObservableObject {
    var postFile = Post.file
    @Published var posts = [Post]()
    @Published var browsing = false
    @Published var showPost = true
    @Published var pins = Set<URL>() {
        didSet {
            if !loading { defaults.set(pins.map { $0.path },forKey:draftKey+".pins") }
        }
    }
    @Published var arranging = false
    @Published var history = [[URL]]()
    @Published var picks = [URL]() {
        didSet {
            if Set(oldValue) != Set(picks) { history.removeAll() }
            if !loading { defaults.set(picks.map { $0.path },forKey:draftKey) } }
    }
    @Published var caption = "" {
        didSet { if !loading { defaults.set(caption,forKey:draftKey+".text") } }
    }
    @Published var folder: URL?
    @Published var all = [URL]()
    @Published var hearts = Set(defaults.stringArray(forKey:"hearts") ?? [])
    @Published var only = false
    @Published var index = 0
    @Published var loading = false
    @Published var error = ""
    var items: [URL] { only ? all.filter { hearts.contains($0.path) } : all }
    var current: URL? { let list = items; return list.indices.contains(index) ? list[index] : nil }
    func move(_ delta:Int) {
        index = max(0,min(items.count-1,index+delta))
    }
    func toggle() {
        guard let url = current else { return }
        if !hearts.insert(url.path).inserted { hearts.remove(url.path) }
        defaults.set(Array(hearts),forKey:"hearts")
        move(0)
    }
    func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }
    func open(_ url:URL) {
        guard (try? url.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == true else { error = "请选择可访问的文件夹"; return }
        folder = url
        loading = true
        pins = []
        picks = []
        caption = ""
        all = []
        only = false
        index = 0
        cache.removeAllObjects()
        defaults.set(url.path,forKey:"folder")
        DispatchQueue.global(qos:.userInitiated).async {
            let files = FileManager.default.enumerator(at:url,includingPropertiesForKeys:[.isRegularFileKey],options:[.skipsHiddenFiles,.skipsPackageDescendants])?.compactMap { entry -> URL? in
                guard let file = entry as? URL, ["jpg","jpeg","png","heic","heif","webp","tif","tiff","gif","avif"].contains(file.pathExtension.lowercased()), (try? file.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile) == true else { return nil }
                return file
            }.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending } ?? []
            DispatchQueue.main.async {
                guard self.folder == url else { return }
                self.all = files
                self.restoreDraft()
                self.loading = false
            }
        }
    }
    init() {
        do { posts = try Post.read(postFile) }
        catch { self.error = "无法读取已保存的排版："+error.localizedDescription }
        cache.totalCostLimit = 180*1024*1024
        if let path = defaults.string(forKey:"folder"), FileManager.default.fileExists(atPath:path) { open(URL(fileURLWithPath:path)) }
        NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            guard let self, !self.browsing, !(NSApp.keyWindow?.firstResponder is NSTextView), NSApp.keyWindow is NSPanel == false, NSApp.modalWindow == nil, event.modifierFlags.intersection([.command,.control,.option]).isEmpty else { return event }
            switch event.keyCode {
            case 36: if !event.isARepeat, let url = self.current { self.showPost = true; self.pick(url) }
            case 123: self.move(-1)
            case 124: self.move(1)
            case 49,3: if !event.isARepeat { self.toggle() }
            default: return event
            }
            return nil
        }
    }
}
struct Viewer: View {
    @ObservedObject var a: Album
    @State var targeted = false
    let pink = Color(red:1,green:0.39,blue:0.49)
    var body: some View {
        HStack(spacing:0) {
        VStack(spacing:0) {
            HStack(spacing:18) {
                Button(action:a.choose) { Label("打开文件夹",systemImage:"folder") }.keyboardShortcut("o")
                Text(a.folder?.lastPathComponent ?? "拾光").bold().lineLimit(1)
                Spacer()
                ForEach([false,true],id:\.self) { fav in
                    Button {
                        let previous = a.current
                        a.only = fav
                        a.index = previous.flatMap { a.items.firstIndex(of:$0) } ?? 0
                    } label: {
                        Text(fav ? "收藏  \(a.all.filter { a.hearts.contains($0.path) }.count)" : "全部  \(a.all.count)")
                            .padding(.horizontal,14).padding(.vertical,7)
                            .background(a.only == fav ? Color.white.opacity(0.15) : .clear,in:Capsule())
                    }.buttonStyle(.plain)
                }
                Button { a.showPost.toggle() } label: { Label("朋友圈 \(a.picks.count)/9",systemImage:"square.grid.3x3.fill") }
                    .disabled(a.loading || a.folder == nil)
            }.padding(16)
            ZStack {
                Color.black.opacity(0.62)
                if a.loading { ProgressView() }
                else if let url = a.current {
                    HStack {
                        arrow(-1)
                        Photo(url:url,size:3200).id(url).scaledToFit().frame(maxWidth:.infinity,maxHeight:.infinity)
                        arrow(1)
                    }.padding(.horizontal,12)
                } else {
                    VStack(spacing:18) {
                        Image(systemName:a.only ? "heart" : "photo.on.rectangle.angled").font(.system(size:50)).foregroundStyle(pink)
                        Text(a.only ? "还没有收藏" : a.folder == nil ? "把照片文件夹拖到这里" : "没有找到可读取的照片").font(.title2)
                        if a.only { Button("返回全部照片") { a.only = false; a.index = 0 } }
                        else { Button("选择文件夹",action:a.choose).controlSize(.large) }
                    }
                }
            }
            if let url = a.current {
                HStack(spacing:16) {
                    Text("\(a.index+1) / \(a.items.count)").monospacedDigit().foregroundStyle(.secondary)
                    Text(url.lastPathComponent).lineLimit(1)
                    Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: { Image(systemName:"folder") }.help("在访达中显示")
                    Spacer()
                    Text("← → 翻页    空格 收藏").lineLimit(1)
                    Button(a.picks.contains(url) ? "移出朋友圈" : "＋ 选入") { a.showPost = true; a.pick(url) }.help("回车键选入或移出").foregroundStyle(.secondary)
                    Button(action:a.toggle) {
                        Image(systemName:a.hearts.contains(url.path) ? "heart.fill" : "heart").font(.title).foregroundStyle(pink)
                    }.buttonStyle(.plain)
                }.padding(.horizontal,22).padding(.vertical,10)
                ScrollViewReader { proxy in
                    ScrollView(.horizontal,showsIndicators:false) {
                        LazyHStack(spacing:8) {
                            ForEach(a.items,id:\.self) { file in
                                Photo(url:file,size:180).scaledToFill().frame(width:62,height:74).clipped()
                                    .overlay(alignment:.topLeading) {
                                        if let n = a.picks.firstIndex(of:file) {
                                            Text("\(n+1)").bold().foregroundStyle(.black).frame(width:20,height:20).background(.mint,in:Circle()).padding(3)
                                        }
                                    }.overlay(alignment:.bottomTrailing) {
                                        if a.hearts.contains(file.path) { Image(systemName:"heart.fill").foregroundStyle(pink).padding(4) }
                                    }.clipShape(RoundedRectangle(cornerRadius:6))
                                    .overlay(RoundedRectangle(cornerRadius:6).strokeBorder(file == url ? pink : .clear,lineWidth:3))
                                    .contentShape(Rectangle()).onTapGesture { a.index = a.items.firstIndex(of:file) ?? 0 }.id(file)
                            }
                        }.padding(.horizontal,18)
                    }.frame(height:78).padding(.bottom,12)
                    .onChange(of:url,initial:true) { proxy.scrollTo(url,anchor:.center) }
                }
            }
        }.frame(minWidth:550)
        if a.showPost { Moments(a:a).disabled(a.loading) }
        }.frame(minWidth:740,minHeight:520).background(Color(white:0.105)).preferredColorScheme(.dark)
        .overlay { if targeted { RoundedRectangle(cornerRadius:12).strokeBorder(pink,lineWidth:4).allowsHitTesting(false) } }
        .onDrop(of:[UTType.fileURL],isTargeted:$targeted) { providers in
            providers.first?.loadDataRepresentation(forTypeIdentifier:UTType.fileURL.identifier) { data,_ in
                if let data, let url = URL(dataRepresentation:data,relativeTo:nil) { DispatchQueue.main.async { a.open(url) } }
            }
            return true
        }.onOpenURL { a.open($0) }
        .alert(a.error,isPresented:Binding(get:{ !a.browsing && !a.error.isEmpty },set:{ _ in a.error = "" })) { Button("好") {} }
    }
    func arrow(_ delta:Int) -> some View {
        Button { a.move(delta) } label: {
            Image(systemName:delta < 0 ? "chevron.left" : "chevron.right").font(.title2).frame(width:40,height:40).background(.white.opacity(0.08),in:Circle())
        }.buttonStyle(.plain).disabled(delta < 0 ? a.index == 0 : a.index == a.items.count-1)
    }
}
final class ShiguangDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let url = Bundle.main.url(forResource:"Icon",withExtension:"icns"),
              let icon = NSImage(contentsOf:url) else { return }
        NSApp.applicationIconImage = icon
        let tile = NSApp.dockTile
        let view = NSImageView(frame:NSRect(origin:.zero,size:tile.size))
        view.imageScaling = .scaleProportionallyUpOrDown
        view.image = icon
        tile.contentView = view
        tile.display()
    }
}

@main struct Shiguang: App {
    @NSApplicationDelegateAdaptor(ShiguangDelegate.self) var delegate
    @StateObject var album = Album()
    var body: some Scene {
        Window("拾光",id:"main") { Viewer(a:album) }.defaultSize(width:1100,height:800)
    }
}
