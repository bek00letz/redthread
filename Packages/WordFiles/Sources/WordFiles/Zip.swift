import Foundation
import Packing

// A Word file is a ZIP archive, and so is a Pages document. What is wrong with one is said in this package's own words.

typealias ZipReader = Packing.ZipReader
typealias ZipWriter = Packing.ZipWriter
typealias XMLText = Packing.XMLText

func inWords<Result>(_ work: () throws -> Result) throws -> Result {
    do {
        return try work()
    } catch let error as ZipError {
        throw switch error {
        case .cutOff: WordFileError.cutOff
        case .damaged: WordFileError.damaged
        case .tooLarge: WordFileError.tooLarge
        case .passwordProtected: WordFileError.passwordProtected
        }
    }
}

extension ZipReader {
    init(_ data: Data, limits: ReadingLimits) throws { self = try inWords { try ZipReader(data, parts: limits.parts) } }
}
