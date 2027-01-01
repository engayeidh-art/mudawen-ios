# رفع «مدوّن» على App Store / Publishing guide

## بالعربي

**قبل ما تبدأ**
1. تأكد من م. عايض أن تحديث الموقع نزل على mudawen.app (طلب الدمج 24). التطبيق ما يسجّل الدخول قبله.
2. جهاز Mac عليه Xcode 26 أو أحدث، وصلاحية على حساب المطوّر اللي بينشر باسمه التطبيق.

**خطوة في Firebase (مشروع `mudawen-f8185`)**
1. Project settings ← Add app ← iOS، ومعرّف الحزمة `app.mudawen`. ملف الإعدادات اللي ينزل ما نحتاجه.
2. Authentication ← Sign-in method ← فعّل Apple. لتطبيق الآيفون ما يلزم Services ID للدخول نفسه.
3. في نفس صفحة Apple عبّي OAuth code flow configuration (رقم الفريق ورقم المفتاح والمفتاح الخاص من حساب المطوّر)، عشان حذف الحساب يلغي ربط Apple.

**التوقيع والرفع**
1. في حساب المطوّر سجّل المعرّف `app.mudawen` وفعّل معه Sign in with Apple. إذا كان المعرّف محجوز، بلّغنا قبل تغييره لأنه مستخدم في Firebase وفي الرجوع من الدخول.
2. افتح `ios/Mudawen.xcodeproj`، وفي Signing & Capabilities اختر فريقك.
3. ارفع رقم البناء `CURRENT_PROJECT_VERSION` مع كل رفعة.
4. Product ← Archive ثم Distribute App. الأرشفة تستخدم إعداد `Store`، وهو الوحيد اللي فيه الدخول بحساب Apple.
5. جرّب على آيفون حقيقي عن طريق TestFlight قبل الإرسال للمراجعة (القائمة تحت).

**تجربة إلزامية على جهاز حقيقي** (الكاميرا والدخول الفعلي ما تجربت إلا على محاكي أو ببيانات تجريبية)
- الدخول بـ Google، والدخول بـ Apple.
- التصوير: 0.5x و1x و2x والكشاف والعدسة الأمامية، والصورة تطابق الإطار.
- صوّر في وضع الطيران، اقفل التطبيق تمامًا، افتحه بدون نت، ثم رجّع النت وتأكد أن الصور ارتفعت.
- صوّر واقفل الشاشة مباشرة، وتأكد أن الرفع يكمل.
- حذف الحساب بحساب تجربة فقط.

## English

**Before you start**
- The site update (pull request 24) must be live on mudawen.app, or nobody can sign in from the app.
- A Mac with Xcode 26 or later, and access to the developer account the app is published under.

**Firebase (`mudawen-f8185`)**: add an iOS app with bundle ID `app.mudawen` (its config file isn't needed) and enable Apple under Authentication ▸ Sign-in method. Fill in its OAuth code flow configuration (team ID, key ID, private key) too: account deletion uses it to revoke the Apple token.

**Build**: register `app.mudawen` with the Sign in with Apple capability, open `ios/Mudawen.xcodeproj`, choose your team, raise the build number, Product ▸ Archive, Distribute. Archive uses the `Store` configuration; `Release` has no Apple sign-in and must not be submitted. `ios/project.yml` is the source of the Xcode project (`xcodegen generate`).

**Test on a real iPhone through TestFlight**: Google and Apple sign-in; camera (0.5x/1x/2x, torch, front lens, photo matches the frame); photos taken in airplane mode, app killed and reopened offline, then uploaded when back online; upload continuing with the screen locked; account deletion with a test account.

### App Store Connect

| Field | Answer |
| --- | --- |
| Name | مدوّن |
| Primary language | Arabic |
| Category | Business (suggestion) |
| Privacy policy | On mudawen.app, footer ▸ سياسة الخصوصية. Apple needs a direct link to it: ask the owner. |
| Encryption | Only standard HTTPS (`ITSAppUsesNonExemptEncryption` is already false) |
| Tracking | No |
| Data collected, linked to the user, for app functionality | name, email, phone number, physical address (property), photos, audio, user ID, other user content |

**Review notes (fill in the account)**

> Mudawen is a tool for building inspectors in Saudi Arabia. The camera, photo storage and uploads are native: photos are kept as files on the device and uploaded by a background URLSession, so inspections work without a network.
> Test account: [Google account made for review] / [password]. To try it: start a new inspection (بدء جولة فحص جديدة), fill in the property, take a photo, save the note.
> Account deletion: الحساب ▸ حذف الحساب.
> The app sells nothing and shows no prices. 

Use a review account without two-step verification and with a sample report in it.

### Known review risks
- **Plans (3.1.1, 3.1.3).** Plans are sold on the website by bank transfer. The app hides prices and has no link to buy, but a plan bought on the site still works in the app. Apple allows that for services sold to organizations; for individual buyers it can ask for in-app purchase.
- **Apple sign-in and deletion.** Apple expects the Sign in with Apple token to be revoked when an account is deleted. The app asks Firebase to do it, which works only with the Apple key filled in (see Firebase above). It has not been tried with a real Apple account: delete a test account, then check that «مدوّن» is gone from the iPhone's Settings ▸ Apple Account ▸ Sign in with Apple.
- **Minimum functionality (4.2).** Most screens come from the site. The review notes above point to what is native.
