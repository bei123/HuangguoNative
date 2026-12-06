import AVFoundation
import MediaPlayer

enum AudioSession {
	/// 视频/音频播放：忽略静音拨片。勿在主线程同步 setActive，避免卡 UI。
	static func activatePlayback() {
		Task.detached(priority: .userInitiated) {
			await activatePlaybackAsync()
		}
	}

	static func activatePlaybackAsync() async {
		let session = AVAudioSession.sharedInstance()
		do {
			try session.setCategory(.playback, mode: .moviePlayback, options: [])
			try session.setActive(true)
		} catch {
			print("[audio] activate failed: \(error)")
		}
		// 清空系统 Now Playing，避免再出「声音」灵动岛（与自建 Live Activity 抢展示）
		await MainActor.run {
			MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
			MPRemoteCommandCenter.shared().playCommand.isEnabled = false
			MPRemoteCommandCenter.shared().pauseCommand.isEnabled = false
			MPRemoteCommandCenter.shared().togglePlayPauseCommand.isEnabled = false
		}
	}
}
