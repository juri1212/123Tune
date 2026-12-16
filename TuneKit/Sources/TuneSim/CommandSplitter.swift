import TuneProtocol

/// Cuts a byte stream into commands.
///
/// Over BLE every write is one command, but TCP is a stream: the app's `\r`
/// and `v@\r` can arrive as one `\rv@\r` chunk. Commands end in `\r`, except
/// the single-byte tuning keys. `$` keep-alives are dropped.
struct CommandSplitter {
    private var pending: [UInt8] = []

    mutating func feed(_ bytes: [UInt8]) -> [[UInt8]] {
        var commands: [[UInt8]] = []
        for byte in bytes where byte != TuneCommand.keepAlive {
            if pending.isEmpty, [TuneCommand.tuningToggle, TuneCommand.tuningAdvanceUp, TuneCommand.tuningAdvanceDown].contains(byte) {
                commands.append([byte])
                continue
            }
            pending.append(byte)
            if byte == 0x0D || pending.count > 64 {
                commands.append(pending)
                pending.removeAll()
            }
        }
        return commands
    }
}
