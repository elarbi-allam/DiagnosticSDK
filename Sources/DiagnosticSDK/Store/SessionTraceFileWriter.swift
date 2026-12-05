import Foundation

enum SessionTraceFileWriter {

    static func overwriteTraceFile(at fileURL: URL, with trace: SessionTrace, password: String?) throws {
        let traceJSONData = try SessionTraceJSONCodec.encode(trace)
        let fileData = try password.map { password in
            try JSONEncoder().encode(TraceEncryptionService.encryptTraceJSON(traceJSONData, password: password))
        } ?? traceJSONData
        let fileManager = FileManager.default
        let modificationDate = (try? fileManager.attributesOfItem(atPath: fileURL.path))?[.modificationDate]
        try fileData.write(to: fileURL, options: .atomic)
        if let modificationDate {
            try? fileManager.setAttributes([.modificationDate: modificationDate], ofItemAtPath: fileURL.path)
        }
    }
}
