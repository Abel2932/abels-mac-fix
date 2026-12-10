import Foundation

// Skips back or forward in whatever is playing (Music, Spotify, a video in the browser, ...), the same way the
// skip buttons in Control Center do. Uses Apple's private MediaRemote framework, loaded from its fixed system path.
enum Media {
    static let skipSeconds = 5.0
    private typealias Send = @convention(c) (Int32, CFDictionary?) -> Bool
    private static let send: Send? = {
        guard let h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW),
              let f = dlsym(h, "MRMediaRemoteSendCommand") else { print("media: MediaRemote not available"); return nil }
        return unsafeBitCast(f, to: Send.self)
    }()

    static func skip(forward: Bool) {
        // MediaRemote commands 17 = skip forward, 18 = skip backward
        _ = send?(forward ? 17 : 18, ["kMRMediaRemoteOptionSkipInterval": skipSeconds] as CFDictionary)
    }
}
