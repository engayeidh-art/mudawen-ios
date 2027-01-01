# مدوّن — تطبيق الآيفون

الكاميرا وحفظ الصور ورفعها وتسجيل الدخول نيتف، وباقي الشاشات من موقع mudawen.app.

- الرفع على App Store: [docs/UPLOAD.md](docs/UPLOAD.md)
- كل دفعة تبني التطبيق وتشغّله على محاكي (`ci/`). و`main` تنشر `Mudawen.ipa` غير موقّع في الإصدار `ios-latest` للتجربة (Sideloadly من ويندوز، والتوقيع المجاني صالح 7 أيام).
- المناداة بين الموقع والتطبيق: `ios/Sources/Mudawen/NativeCalls.swift`، ومقابلها في الموقع `src/lib/nativeApp.ts`.
