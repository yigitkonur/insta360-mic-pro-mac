import Foundation

enum TapTestSignal {
    /// A steady-state 10 ms LC3 frame encoded by liblc3 1.1.3 at 96 kbps.
    /// Source: 480 S16 samples of round(3300 * sin(n * pi / 24)), repeated at 48 kHz.
    private static let frame = Data(base64Encoded:
        "0dVL+/04F2iQbYNtqHsoIoSui7bRvvkcIg9Qpkgj9pWs1gCrHZd/EX2dN/FKQhNzQwILW4oxaUp4zSaD" +
        "Zk7Mledi4KXJhwTwfD8Q8xE4fPgMFYhSFJg/gy9UsDTJjKWa4tchnIkgO+gHsQ7h5wPHBqRP9EiXyTX0"
    )

    /// Match the transmitter's three-frame packet. Decode once so the clocked
    /// producer can reuse one seamless buffer without file or Bluetooth access.
    static func packet() throws -> [Int16] {
        guard let frame, frame.count == 120 else { throw LC3Error.invalidPacket }
        func le16(_ n: Int) -> Data { Data([UInt8(truncatingIfNeeded: n), UInt8(n >> 8)]) }
        var body = Data([0, 0])
        for i in 0..<3 {
            body += encoded32(UInt32(i * 10))
            body += Data([122, 0, 120, 0])
            body += frame
        }
        let header = Data([0xfc, 0xef, 0xfd, 0xf1, 0xff, 0xff]) + le16(body.count + 8)
        let info = le16(1) + le16(Int(wallpaperCRC(body))) + le16(body.count) + le16(0)
        var stream = LC3PacketStream()
        guard case let .audio(packet)? = stream.append(header + info + body).first,
              packet.frames.count == 3 else { throw LC3Error.invalidPacket }

        let decoder = try DynamicLC3Decoder()
        var samples: [Int16] = []
        // Prime the overlap between frames before starting the loop.
        guard decoder.decodeS16(frame).1 else { throw LC3Error.invalidPacket }
        for subframe in packet.frames {
            let (pcm, ok) = decoder.decodeS16(subframe.data)
            guard ok, pcm.count == 480 else { throw LC3Error.invalidPacket }
            samples += pcm
        }
        return samples
    }
}
