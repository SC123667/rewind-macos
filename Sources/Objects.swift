import Foundation

extension History {
    private var marker:Data {Data([0,82,87,56])}
    func packed(_ data:Data)->Data {
        guard data.count>4096,let zipped=try? (data as NSData).compressed(using:.lzfse),zipped.length+4<data.count else {return data}
        return marker+(zipped as Data)
    }
    func unpack(_ data:Data)throws->Data {
        if data.starts(with:marker) {return try (data.dropFirst(4) as NSData).decompressed(using:.lzfse) as Data}
        return data
    }
    func usingBlobs<T>(_ keys:[String?],_ body:([String])throws->T) throws ->T {
        let temp=home.child("tmp").child(UUID().uuidString)
        defer {if temp.exists {try? fm.removeItem(at:temp)}}
        let names=try keys.enumerated().map {i,key -> String in
            guard let key else {return "/dev/null"}
            let value=try blob(key),stored=try object(key)
            if (try stored.resourceValues(forKeys:[.fileSizeKey])).fileSize==value.count {return stored.path}
            try temp.folder()
            let file=temp.child(String(i))
            try value.write(to:file,options:.withoutOverwriting)
            return file.path
        }
        return try body(names)
    }
}
