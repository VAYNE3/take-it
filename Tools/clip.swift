// Makes a one second test clip.
import AVFoundation
let u = URL(fileURLWithPath: CommandLine.arguments[1]); try? FileManager.default.removeItem(at: u)
let w = try AVAssetWriter(outputURL: u, fileType: .mp4)
let i = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 240])
let a = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: i, sourcePixelBufferAttributes: nil)
w.shouldOptimizeForNetworkUse = true; w.add(i); w.startWriting(); w.startSession(atSourceTime: .zero)
for n in 0..<30 {
    var b: CVPixelBuffer?; CVPixelBufferCreate(nil, 320, 240, kCVPixelFormatType_32BGRA, nil, &b)
    CVPixelBufferLockBaseAddress(b!, []); memset(CVPixelBufferGetBaseAddress(b!)!, Int32(40 + n * 6), CVPixelBufferGetDataSize(b!)); CVPixelBufferUnlockBaseAddress(b!, [])
    while !i.isReadyForMoreMediaData { usleep(1000) }
    a.append(b!, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: 30))
}
i.markAsFinished(); let s = DispatchSemaphore(value: 0); w.finishWriting { s.signal() }; s.wait()
