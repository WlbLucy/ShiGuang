import AppKit
import Vision

private struct Look {
    let light, warmth, contrast, face, x: Double
    static func read(_ url: URL) -> Look? {
        guard let image = decode(url,480)?.cgImage(forProposedRect:nil,context:nil,hints:nil) else { return nil }
        let side = min(image.width,image.height)
        let rect = CGRect(x:(image.width-side)/2,y:(image.height-side)/2,width:side,height:side)
        guard let square = image.cropping(to:rect),
              let context = CGContext(data:nil,width:32,height:32,bitsPerComponent:8,bytesPerRow:128,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
              let bytes = context.data?.assumingMemoryBound(to:UInt8.self) else { return nil }
        context.draw(square,in:CGRect(x:0,y:0,width:32,height:32))
        var l = 0.0, w = 0.0, q = 0.0
        for i in stride(from:0,to:4096,by:4) {
            let r = Double(bytes[i]), g = Double(bytes[i+1]), b = Double(bytes[i+2])
            let y = (0.3*r+0.59*g+0.11*b)/255
            l += y
            q += y*y
            w += (r-b)/255
        }
        l /= 1024
        let request = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cgImage:square).perform([request])
        let box = request.results?.map(\.boundingBox).max { $0.width < $1.width }
        return Look(light:l,warmth:w/1024,contrast:sqrt(max(0,q/1024-l*l)),face:Double(box?.width ?? 0),x:Double(box?.midX ?? 0.5)-0.5)
    }
}

private let analysisQueue = DispatchQueue(label:"shiguang.layout",qos:.userInitiated)

extension Album {
    func recommend() {
        let files = picks
        let locked = pins
        guard files.count - locked.count >= 2, !arranging else { return }
        let past = Array(history.suffix(5))
        arranging = true
        analysisQueue.async {
            let looks = files.compactMap { url in autoreleasepool { Look.read(url) } }
            let order = looks.count == files.count ? arrange(files,looks,past,locked) : nil
            DispatchQueue.main.async {
                self.arranging = false
                guard self.picks == files, self.pins == locked else { return }
                guard let order else { self.error = "有照片无法读取，请检查原图后重试"; return }
                self.history.append(files)
                self.picks = order
            }
        }
    }
    func undoOrder() {
        if let old = history.popLast() { picks = old }
    }
}

private func arrange(_ files:[URL], _ looks:[Look], _ past:[[URL]], _ locked:Set<URL>) -> [URL] {
    let n = files.count
    let columns = n == 4 ? 2 : min(n,3)
    let center = n == 9 ? 4 : 0
    let edges = (0..<n).flatMap { i -> [(Int,Int)] in
        var result = [(Int,Int)]()
        if i%columns != columns-1 && i+1<n { result.append((i,i+1)) }
        if i+columns<n { result.append((i,i+columns)) }
        return result
    }
    let recent = past.map { row in row.compactMap { files.firstIndex(of:$0) } }
    let indices = Array(files.indices)
    let free = indices.filter { !locked.contains(files[$0]) }
    var best = indices
    best.swapAt(free[0],free[1])
    var high = -Double.infinity
    for _ in 0..<3000 {
        var p = indices
        for (i,j) in zip(free,free.shuffled()) { p[i] = j }
        if p == indices { continue }
        let hero = looks[p[center]]
        var score = 2*hero.contrast + hero.face - abs(hero.x)
        for (i,j) in edges {
            let a = looks[p[i]], b = looks[p[j]]
            let difference = abs(a.light-b.light)
            score -= abs(difference-0.12) + abs(a.warmth-b.warmth)*0.6
            score += min(0.22,abs(a.face-b.face))*0.8
        }
        for i in indices {
            let a = looks[p[i]]
            let col = Double(i%columns)-Double(columns-1)/2
            score -= a.x*col*0.5
            if p[i] == i { score -= 0.12 }
            if n == 9 && i<4 { score -= abs(a.light-looks[p[8-i]].light)*0.75 }
        }
        for row in recent {
            if row == p { score -= 10 }
            for i in row.indices where row[i] == p[i] { score -= 0.08 }
        }
        if score > high { high = score; best = p }
    }
    return best.map { files[$0] }
}
