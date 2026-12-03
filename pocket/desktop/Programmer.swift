import Foundation

enum Programmer {
    static func serial(for port:String) -> String? {
        let name=(port as NSString).lastPathComponent
        let prefix="cu.usbserial-"
        guard name.hasPrefix(prefix), name.count>prefix.count+1,
              name.last=="0" || name.last=="1" else {return nil}
        return String(name.dropFirst(prefix.count).dropLast())
    }
    static func run(file:URL, serial:String, flash:Bool, output:@escaping (String)->Void) throws -> Int32 {
        guard file.pathExtension.lowercased()=="fs", FileManager.default.isReadableFile(atPath:file.path),
              !serial.isEmpty else {throw CocoaError(.fileReadInvalidFileName)}
        let executable=Bundle.main.resourceURL!.appendingPathComponent("Programmer/openFPGALoader")
        let job=Process(),pipe=Pipe()
        job.executableURL=executable
        job.arguments=["-b","tangnano20k","--ftdi-serial",serial]+(flash ? ["-f","--verify"] : ["-m"])+[file.path]
        job.standardOutput=pipe;job.standardError=pipe
        try job.run()
        pipe.fileHandleForWriting.closeFile()
        while true {
            let bytes=pipe.fileHandleForReading.availableData
            if bytes.isEmpty {break}
            output(String(decoding:bytes,as:UTF8.self).replacingOccurrences(of:"\r",with:"\n"))
        }
        job.waitUntilExit()
        return job.terminationStatus
    }
}
