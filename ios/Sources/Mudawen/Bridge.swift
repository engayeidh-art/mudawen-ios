import UIKit
import WebKit

/// Small JS ↔ Swift bridge. The site is NOT changed for iOS: this script only fills in what
/// WKWebView lacks (navigator.vibrate, window.print) and tells the shell when the camera is live,
/// so the screen does not dim mid-inspection. Handler name: `mudawen`.
enum Bridge {
    static let handlerName = "mudawen"

    static var userScript: WKUserScript {
        let js = """
        (function(){
          if (window.MUDAWEN_NATIVE) return;
          var post = function(m){ try { window.webkit.messageHandlers.\(handlerName).postMessage(m); } catch(e){} };
          window.MUDAWEN_NATIVE = { platform: 'ios', version: '\(Config.appVersion)' };
          var mark = function(){ if (document.documentElement) document.documentElement.classList.add('native-ios'); };
          mark(); document.addEventListener('DOMContentLoaded', mark);

          // Haptics
          try {
            Object.defineProperty(navigator, 'vibrate', { configurable: true, value: function(p){
              var ms = Array.isArray(p) ? p.reduce(function(a,b){ return a + (+b||0); }, 0) : (+p||0);
              if (ms > 0) post({ t: 'haptic', ms: ms, pattern: Array.isArray(p) && p.length > 1 });
              return true;
            }});
          } catch(e){}

          // Printing (WKWebView ignores window.print)
          try { window.print = function(){ post({ t: 'print' }); }; } catch(e){}

          // Keep the screen awake while a camera stream is live.
          var md = navigator.mediaDevices, live = 0;
          if (md && md.getUserMedia) {
            var gum = md.getUserMedia.bind(md);
            md.getUserMedia = function(c){
              return gum(c).then(function(s){
                s.getVideoTracks().forEach(function(tr){
                  live++; post({ t: 'awake', on: true });
                  var done = false, end = function(){ if (done) return; done = true; live = Math.max(0, live-1); if (!live) post({ t: 'awake', on: false }); };
                  tr.addEventListener('ended', end);
                  var stop = tr.stop.bind(tr); tr.stop = function(){ stop(); end(); };
                });
                return s;
              });
            };
          }

          // Native-app feel: no long-press callouts on buttons/images (inputs stay normal).
          var css = 'html.native-ios body{-webkit-touch-callout:none;-webkit-text-size-adjust:100%}'
                  + 'html.native-ios input,html.native-ios textarea,html.native-ios [contenteditable]{-webkit-touch-callout:default}';
          var addCss = function(){ var st = document.createElement('style'); st.textContent = css; (document.head||document.documentElement).appendChild(st); };
          if (document.head) addCss(); else document.addEventListener('DOMContentLoaded', addCss);
        })();
        """
        return WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true)
    }

    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let notify = UINotificationFeedbackGenerator()

    @MainActor
    static func haptic(ms: Double, pattern: Bool) {
        if pattern { notify.notificationOccurred(.warning) }
        else if ms <= 12 { light.impactOccurred() }
        else if ms <= 45 { medium.impactOccurred() }
        else { notify.notificationOccurred(.success) }
    }

    @MainActor
    static func setKeepAwake(_ on: Bool) { UIApplication.shared.isIdleTimerDisabled = on }
}
