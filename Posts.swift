import SwiftUI

struct Post: Codable, Identifiable {
    var id = UUID()
    let folder: String
    let photos: [String]
    let pins: [String]
    let caption: String
    var created = Date().timeIntervalSince1970

    static let file = URL.applicationSupportDirectory.appending(path:"Shiguang/posts.json")
    static func read(_ file:URL) throws -> [Post] {
        guard FileManager.default.fileExists(atPath:file.path) else { return [] }
        return try JSONDecoder().decode([Post].self,from:Data(contentsOf:file))
    }
}

extension Album {
    var savedPosts: [Post] { posts.filter { $0.folder == folder?.path } }
    var saved: Bool {
        savedPosts.contains { post in
            post.photos == picks.map(\.path) && post.caption == caption && Set(post.pins) == Set(pins.map(\.path))
        }
    }
    @discardableResult func savePost(new:Bool = false) -> Bool {
        guard let folder, !loading, !arranging else { return false }
        if !saved && (!picks.isEmpty || !caption.isEmpty) {
            let post = Post(folder:folder.path,photos:picks.map(\.path),pins:pins.map(\.path),caption:caption)
            do {
                var updated = try Post.read(postFile)
                updated.insert(post,at:0)
                try FileManager.default.createDirectory(at:postFile.deletingLastPathComponent(),withIntermediateDirectories:true)
                try JSONEncoder().encode(updated).write(to:postFile,options:.atomic)
                posts = updated
            } catch {
                self.error = "保存失败，当前草稿已保留。"+error.localizedDescription
                return false
            }
        }
        if new {
            pins = []
            picks = []
            caption = ""
            history = []
        }
        return true
    }
    func resumePost(_ post:Post) -> Bool {
        let files = post.photos.map { URL(fileURLWithPath:$0) }
        guard folder?.path == post.folder, files.allSatisfy({ all.contains($0) && FileManager.default.isReadableFile(atPath:$0.path) }) else {
            error = "找不到部分原图，请恢复原文件后再编辑"
            return false
        }
        guard savePost() else { return false }
        history = []
        picks = files
        pins = Set(files.filter { post.pins.contains($0.path) })
        caption = post.caption
        if let first = files.first {
            only = false
            index = all.firstIndex(of:first) ?? 0
        }
        return true
    }
}

struct Archive: View {
    @ObservedObject var a: Album
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text("已保存 · "+(a.folder?.lastPathComponent ?? "")).font(.title2.bold())
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text("继续编辑前会自动保存当前草稿。修改后另存为新版本，原记录保留。").foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(spacing:16) {
                    ForEach(a.savedPosts) { post in
                        HStack(alignment:.top,spacing:18) {
                            grid(post)
                            VStack(alignment:.leading,spacing:12) {
                                Text(Date(timeIntervalSince1970:post.created).formatted(date:.abbreviated,time:.shortened)).bold()
                                Text("\(post.photos.count) 张照片 · 固定 \(post.pins.count) 张").foregroundStyle(.secondary)
                                Text(post.caption.isEmpty ? "未填写文案" : post.caption).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                                Button("继续编辑") {
                                    if a.resumePost(post) { dismiss() }
                                }.buttonStyle(.borderedProminent)
                            }
                            Spacer(minLength:0)
                        }.padding(14).background(.white.opacity(0.07),in:RoundedRectangle(cornerRadius:12))
                    }
                }
            }
        }.padding(22).frame(width:610,height:560)
        .alert(a.error,isPresented:Binding(get:{ !a.error.isEmpty },set:{ _ in a.error = "" })) { Button("好") {} }
    }
    func grid(_ post:Post) -> some View {
        let n = post.photos.count
        let width:CGFloat = n == 1 ? 234 : 76
        let columns = n == 1 ? 1 : n == 4 ? 2 : 3
        return LazyVGrid(columns:Array(repeating:GridItem(.fixed(width),spacing:3),count:columns),spacing:3) {
            ForEach(post.photos,id:\.self) { path in
                Photo(url:URL(fileURLWithPath:path),size:480)
                    .aspectRatio(contentMode:n == 1 ? .fit : .fill)
                    .frame(width:width,height:width).clipped()
            }
        }.frame(width:234)
    }
}
