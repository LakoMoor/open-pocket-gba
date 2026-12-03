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
        return try execute(serial:serial,arguments:(flash ? ["-f","--verify"] : ["-m"])+[file.path],output:output)
    }
    static func romImage(_ file:URL) throws -> Data {
        let bytes=try Data(contentsOf:file)
        guard file.pathExtension.lowercased()=="gba", !bytes.isEmpty, bytes.count<=0x5ffff0 else {
            throw NSError(domain:"Studio",code:1,userInfo:[NSLocalizedDescriptionKey:"Выберите .gba размером до 6 МиБ минус 16 байт."])
        }
        var crc:UInt32=0xffffffff
        for byte in bytes {
            crc ^= UInt32(byte)
            for _ in 0..<8 {crc = crc & 1 == 1 ? (crc >> 1)^0xedb88320 : crc >> 1}
        }
        var result=Data("GBAR".utf8)
        for word in [UInt32(bytes.count),~crc,UInt32(1)] {
            var value=word.littleEndian
            withUnsafeBytes(of:&value){result.append(contentsOf:$0)}
        }
        result.append(bytes);return result
    }
    static func installROM(image:Data,firmware:URL,serial:String,output:@escaping (String)->Void) throws -> Int32 {
        // Check the physical device capacity before writing the 2..8 MiB region.
        var detected=""
        let detection=try execute(serial:serial,arguments:["--detect","-f"]) {detected += $0;output($0)}
        guard detection==0,detected.contains("0xef4017") else {
            throw NSError(domain:"Studio",code:2,userInfo:[NSLocalizedDescriptionKey:"Нужна Flash Winbond W25Q64 (8 МиБ). Запись ROM отменена."])
        }
        let temp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".bin")
        try image.write(to:temp,options:.atomic)
        defer {try? FileManager.default.removeItem(at:temp)}
        let romCode=try execute(serial:serial,arguments:["-f","--verify","-o","0x200000","--file-type","bin",temp.path],output:output)
        guard romCode==0 else{return romCode}
        return try run(file:firmware,serial:serial,flash:true,output:output)
    }
    private static func execute(serial:String,arguments:[String],output:@escaping (String)->Void) throws -> Int32 {
        let executable=Bundle.main.resourceURL!.appendingPathComponent("Programmer/openFPGALoader")
        let job=Process(),pipe=Pipe()
        job.executableURL=executable
        job.arguments=["-b","tangnano20k","--ftdi-serial",serial]+arguments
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
