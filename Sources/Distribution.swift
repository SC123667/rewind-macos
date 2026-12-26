import Foundation
#if canImport(Sparkle)
import Sparkle
#endif

final class Distribution:NSObject {
    static let shared=Distribution()
    static var repository:String? {Bundle.main.object(forInfoDictionaryKey:"RewindRepository") as? String}
    static var portable:Bool {Bundle.main.object(forInfoDictionaryKey:"RewindPortable") as? Bool == true}
    var beta=false
    #if canImport(Sparkle)
    private lazy var controller=SPUStandardUpdaterController(startingUpdater:true,updaterDelegate:self,userDriverDelegate:nil)
    var enabled:Bool {!Self.portable && Bundle.main.object(forInfoDictionaryKey:"SUPublicEDKey") != nil}
    func configure(_ options:RecorderSettings){
        guard enabled else {return}
        beta=options.allowBeta==true
        let updater=controller.updater
        updater.automaticallyChecksForUpdates=options.automaticUpdates==true
        if updater.allowsAutomaticUpdates {updater.automaticallyDownloadsUpdates=options.automaticUpdates==true && options.downloadUpdates==true}
    }
    func check(){if enabled {controller.checkForUpdates(nil)}}
    #else
    var enabled:Bool {false}
    func configure(_ options:RecorderSettings){}
    func check(){}
    #endif
}
#if canImport(Sparkle)
extension Distribution:SPUUpdaterDelegate {
    func allowedChannels(for updater:SPUUpdater)->Set<String> {beta ? ["beta"]:[]}
}
#endif
