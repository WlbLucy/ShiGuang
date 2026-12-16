import SwiftUI

extension Album {
    var draftKey: String { "moments." + (folder?.path ?? "") }
    func restoreDraft() {
        picks = (defaults.stringArray(forKey:draftKey) ?? []).compactMap { path in all.first { $0.path == path } }
        let saved = Set(defaults.stringArray(forKey:draftKey+".pins") ?? [])
        pins = Set(picks.filter { saved.contains($0.path) })
        caption = defaults.string(forKey:draftKey+".text") ?? ""
    }
    func togglePin(_ file:URL) {
        guard let i = picks.firstIndex(of:file) else { return }
        if pins.contains(file) { pins.remove(file) }
        else {
            pins.insert(file)
            history.removeAll { $0[i] != file }
        }
    }
    func pick(_ file: URL) {
        if picks.contains(file) {
            guard !pins.contains(file) else { error = "请先取消这张照片的固定"; return }
            guard let last = picks.last, !pins.contains(last) else {
                error = "最后一张固定在第 \(picks.count) 格，减少张数前请先取消它的固定"
                return
            }
            var free = picks.filter { $0 != file && !pins.contains($0) }.makeIterator()
            picks = picks.dropLast().compactMap { pins.contains($0) ? $0 : free.next() }
        }
        else if picks.count < 9 { picks.append(file) }
        else { error = "最多选 9 张，请先移除一张" }
    }
    func swap(_ path:String, with file:URL) -> Bool {
        guard let i = picks.firstIndex(where:{ $0.path == path }), let j = picks.firstIndex(of:file) else { return false }
        guard i != j, !pins.contains(picks[i]), !pins.contains(file) else { return false }
        history.append(picks)
        picks.swapAt(i,j)
        return true
    }
}

struct Moments: View {
    @ObservedObject var a: Album
    @State private var hover: URL?
    @State private var copied: String?
    let ideas = [
        ("光影","光有了形状，我刚好在场。"),
        ("简短","今日份的我，宜存档。"),
        ("俏皮","摄影师说选几张，我说这已经是精简版了。"),
        ("温柔","想把今天的自己，送给很多年以后的我。"),
        ("随性","没什么特别的日子，就是很喜欢这组照片。"),
        ("留白","光落下来的那几秒。"),
        ("自信","这次不挑最好看的一张了，每一张我都喜欢。"),
        ("极简","📷  最近的一小卷")
    ]
    var body: some View {
        VStack(spacing:12) {
            HStack {
                Text("朋友圈预览").font(.headline)
                Spacer()
                Text("\(a.picks.count) / 9").monospacedDigit()
                Button { a.showPost = false } label: { Image(systemName:"xmark.circle.fill") }.buttonStyle(.plain)
            }
            HStack {
                Button(a.saved ? "已保存 ✓" : "保存") { a.savePost() }
                    .keyboardShortcut("s").disabled(a.saved || a.picks.isEmpty)
                Button("保存并新建") { a.savePost(new:true) }.disabled(a.picks.isEmpty && a.caption.isEmpty)
                Spacer()
                Button("已保存 (\(a.savedPosts.count))") { a.browsing = true }.disabled(a.savedPosts.isEmpty)
            }.disabled(a.arranging)
            .sheet(isPresented:$a.browsing) { Archive(a:a) }
            HStack {
                Button { a.recommend() } label: {
                    Label(a.arranging ? "正在分析…" : "推荐排版",systemImage:"wand.and.stars")
                }.buttonStyle(.borderedProminent).tint(.teal).disabled(a.picks.count - a.pins.count < 2 || a.arranging)
                Spacer()
                Button("撤销") { a.undoOrder() }.disabled(a.history.isEmpty || a.arranging)
            }
            Text(a.picks.count < 2 ? "选入至少 2 张照片后即可推荐" : "悬停点图钉固定位置 · 已固定 \(a.pins.count) 张")
                .font(.caption).foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    preview
                    Text("拖动照片交换位置 · 点击查看 · 悬停移除").font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Text("我的文案").bold()
                        Spacer()
                        Button(copied == a.caption ? "已复制" : "复制文案") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(a.caption,forType:.string)
                            copied = a.caption
                        }.disabled(a.caption.isEmpty)
                    }
                    TextEditor(text:$a.caption).font(.body).frame(height:58).padding(6).scrollContentBackground(.hidden).background(.white.opacity(0.08),in:RoundedRectangle(cornerRadius:7))
                    Text("备选文案 · 点击使用").foregroundStyle(.secondary)
                    ForEach(ideas,id:\.0) { tag,line in
                        Button { a.caption = line; copied = nil } label: {
                            HStack(alignment:.top) {
                                Text(tag).foregroundStyle(.mint)
                                Text(line).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                                Spacer()
                            }.padding(10).background(.white.opacity(0.06),in:RoundedRectangle(cornerRadius:7))
                        }.buttonStyle(.plain)
                    }
                }
            }
            Button("在访达中选中原图") { NSWorkspace.shared.activateFileViewerSelecting(a.picks) }.disabled(a.picks.isEmpty)
        }.padding(15).frame(width:362).background(Color(white:0.14))
    }
    var preview: some View {
        HStack(alignment:.top,spacing:10) {
            Image(systemName:"person.fill").foregroundStyle(.white).frame(width:36,height:36).background(Color.teal.gradient,in:RoundedRectangle(cornerRadius:6))
            VStack(alignment:.leading,spacing:7) {
                Text("我").bold().foregroundStyle(Color(red:0.32,green:0.4,blue:0.55))
                if !a.caption.isEmpty { Text(a.caption).foregroundStyle(.black).fixedSize(horizontal:false,vertical:true) }
                if a.picks.isEmpty {
                    Text("点击大图下方的「选入」添加照片").foregroundStyle(.gray).frame(height:80)
                } else {
                    let cols = a.picks.count == 1 ? 1 : a.picks.count == 4 ? 2 : 3
                    LazyVGrid(columns:Array(repeating:GridItem(.fixed(a.picks.count == 1 ? 200 : 84),spacing:3),count:cols),alignment:.leading,spacing:3) {
                        ForEach(a.picks,id:\.self) { file in tile(file) }
                    }.frame(width:258,alignment:.leading)
                }
                HStack {
                    Text("刚刚").font(.caption).foregroundStyle(.gray)
                    Spacer()
                    Image(systemName:"ellipsis").foregroundStyle(.indigo).padding(5).background(Color.black.opacity(0.05))
                }
            }
            Spacer(minLength:0)
        }.padding(12).background(.white,in:RoundedRectangle(cornerRadius:10))
    }
    func tile(_ file:URL) -> some View {
        Photo(url:file,size:540).aspectRatio(contentMode:a.picks.count == 1 ? .fit : .fill).frame(width:a.picks.count == 1 ? 200 : 84,height:a.picks.count == 1 ? 200 : 84).clipped().contentShape(Rectangle())
            .onTapGesture {
                if !a.items.contains(file) { a.only = false }
                a.index = a.items.firstIndex(of:file) ?? 0
            }
            .draggable(file.path)
            .dropDestination(for:String.self) { values,_ in return a.swap(values.first ?? "",with:file) }
            .overlay(alignment:.topLeading) {
                if hover == file || a.pins.contains(file) {
                    Button { a.togglePin(file) } label: {
                        Image(systemName:a.pins.contains(file) ? "pin.fill" : "pin")
                            .font(.system(size:13,weight:.semibold))
                            .foregroundStyle(a.pins.contains(file) ? Color.black : .white)
                            .frame(width:24,height:24)
                            .background(a.pins.contains(file) ? Color.mint : .black.opacity(0.65),in:Circle())
                    }.buttonStyle(.plain).padding(3).help(a.pins.contains(file) ? "取消固定" : "固定当前位置")
                }
            }
            .overlay(alignment:.topTrailing) {
                if hover == file && !a.pins.contains(file) {
                    Button { a.pick(file) } label: { Image(systemName:"xmark.circle.fill").font(.title2).foregroundStyle(.white,.black.opacity(0.65)) }.buttonStyle(.plain).padding(3)
                }
            }.onHover { inside in hover = inside ? file : nil }
    }
}
