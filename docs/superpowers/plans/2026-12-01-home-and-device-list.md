# ホームの二択化と端末一覧 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** ホームを「カメラにする／映像を見る」の二択にし、設定画面に「いまアプリを開いている端末」の一覧（カメラ／ディスプレイ／待機中）を出す。

**Architecture:** 端末がいることを知らせる専用の Bonjour サービス `_uchidake-here._udp` を足す。TXT レコードの読み書きと一覧の組み立てはネットワークを使わない型に切り出して単体テストし、広告（`PresenceBeacon`）と探索（`DeviceFinder`）は薄く保つ。カメラ用の広告 `_uchidake._udp` と台数確認には触らない。

**Tech Stack:** Swift / SwiftUI / Network.framework（NWListener・NWBrowser）/ XCTest / XcodeGen（`project.yml`）

**Spec:** `docs/superpowers/specs/2026-12-01-home-and-device-list-design.md`

## Global Constraints

- サービス種別は `_uchidake-here._udp`。`Info.plist` と `project.yml` の `NSBonjourServices` の両方に足す。
- TXT レコードのキーは `f`（組の目印）・`i`（端末の ID）・`n`（名前）・`m`（役割 `c` / `v` / `h`）。
- 端末の名前の保存先は UserDefaults の `cameraName` のまま。端末の ID は `cameraDeviceID` のまま。
- 名前は 20 文字まで、前後の空白を落とし、空なら既定の名前（`UIDevice.current.model`）。
- `CameraAdvert`・`CameraCensus`・`CameraEngine` の動きは変えない。
- 一覧のための広告・探索の失敗で、カメラの開始と視聴を止めない。
- 文言は日本語が元。足した・変えた文言は `Localizable.xcstrings` に英語を入れる。
- ファイルを足したら `xcodegen generate` で `Uchidake.xcodeproj` を作り直す。
- 確認は `scripts/check.sh --ios`。コミットは英語の 1 行 + `Co-Authored-By` 行。

## Review Focus

1. 絵文字だらけの名前: 20 文字でも UTF-8 で 255 バイト（TXT の 1 項目の上限）を超えうる。`n` は 200 バイトに収まるまで末尾の文字を落とす（Task 1 のテスト）。
2. 同じ ID の広告が 2 つ見つかる（Wi-Fi と AWDL、作り直しの途中）: 1 行にまとめ、役割が食い違えば待機中でないほうを出す（Task 1）。
3. 自分の広告が探索結果に混ざる／混ざらない: どちらでも自分の行はちょうど 1 行、いちばん上（Task 1）。
4. `n` が空・`m` が知らない値・`f` が別の組: 空の名前と別の組は出さない、知らない役割は待機中（Task 1）。
5. カメラの一覧を開いたまま背面に回る: 広告をやめる。映像を開いて見ているときは続ける（Task 2 の `shouldAdvertise` のテスト）。

---

### Task 1: 広告の中身・一覧・名前（ネットワーク無し）

**Files:**
- Create: `Uchidake/Presence/DeviceAdvert.swift`
- Test: `UchidakeTests/DevicePresenceTests.swift`
- Modify: `Uchidake/Camera/CameraStation.swift`（`deviceID()` を `DeviceIdentity.id()` に置き換える）

**Interfaces — Produces:**

```swift
enum DeviceRole: String { case camera = "c", viewer = "v", idle = "h" }

struct DeviceAdvert: Equatable {
    var familyTag: String; var deviceID: String; var name: String; var role: DeviceRole
    init(familyTag:deviceID:name:role:)
    init?(txt: [String: String])      // f・i・n が無い／空なら nil。m が無い・知らない値なら .idle
    var txt: [String: String]         // ["f","i","n","m"]
}

struct RosterEntry: Identifiable, Equatable { let id: String; let name: String; let role: DeviceRole; let isMe: Bool }

enum DeviceRoster {
    /// 自分がいちばん上（found に自分がいてもいなくても、me の内容で 1 行）。ほかは同じ組だけ、ID でまとめ、名前の順（同じ名前は ID の順）。
    static func entries(me: DeviceAdvert, found: [DeviceAdvert]) -> [RosterEntry]
}

enum DeviceName {
    static let storageKey = "cameraName"
    static let maxLength = 20
    static let maxBytes = 200
    static var fallback: String       // UIDevice.current.model
    static func tidy(_ raw: String, fallback: String) -> String
}

enum DeviceIdentity { static func id() -> String }   // UserDefaults "cameraDeviceID"。無ければ UUID を作って保存
```

- [ ] **Step 1: 失敗するテストを書く**（`DevicePresenceTests`）
  - `testAdvertSurvivesTXT`: `DeviceAdvert(familyTag:"t", deviceID:"a", name:"リビング", role:.camera).txt == ["f":"t","i":"a","n":"リビング","m":"c"]` で、`init?(txt:)` で元に戻る。
  - `testBrokenTXT`: `[:]`、`n` が空、`i` が空は nil。`m:"x"` と `m` 無しは `.idle`。
  - `testRosterPutsMeFirstOnce`: found に自分（同じ ID・役割 `.camera` の古い広告）が混ざっていても、先頭は `isMe == true` で `me` の役割、自分は 1 行だけ。found が空でも 1 行。
  - `testRosterDropsOtherFamilies`: `familyTag` が違う広告は出ない。
  - `testRosterMergesSameID`: 同じ ID が `.idle` と `.camera` で 2 つ → 1 行で `.camera`。
  - `testRosterSortsByName`: 名前 `["リビング","iPad","iPhone"]` → `["iPad","iPhone","リビング"]`（`<` の順）。同じ名前 2 台は両方出る。
  - `testTidyName`: `"  リビング \n"` → `"リビング"`、空と空白だけ → fallback、25 文字 → 先頭 20 文字、`String(repeating: "👨‍👩‍👧‍👦", count: 20)` → UTF-8 で 200 バイト以下かつ空でない。
- [ ] **Step 2: `xcodegen generate` のあと `scripts/check.sh --ios` を走らせ、コンパイルエラーで失敗することを確かめる**
- [ ] **Step 3: `DeviceAdvert.swift` に上の型を書く。`CameraStation.deviceID()` を消して `DeviceIdentity.id()` を呼ぶ**
- [ ] **Step 4: `scripts/check.sh --ios` が通る**
- [ ] **Step 5: コミット**（`Add device advert, roster and name model for presence`）

### Task 2: 広告と探索、役割の伝え方

**Files:**
- Create: `Uchidake/Presence/PresenceBeacon.swift`、`Uchidake/Presence/DeviceFinder.swift`
- Modify: `Uchidake/UchidakeApp.swift`、`Uchidake/Views/ViewerViews.swift`、`Uchidake/Info.plist`、`project.yml`、`Uchidake/InfoPlist.xcstrings`
- Test: `UchidakeTests/DevicePresenceTests.swift`

**Interfaces — Consumes:** Task 1 の `DeviceAdvert`・`DeviceRole`・`DeviceName`・`DeviceIdentity`、既存の `CameraAdvert.familyTag(key:)`・`Problem`。

**Interfaces — Produces:**

```swift
@MainActor final class PresenceBeacon {
    static let serviceType = "_uchidake-here._udp"
    /// nil で広告をやめる。前と同じ値なら何もしない。違えば待ち受けを捨てて作り直す。
    func set(_ advert: DeviceAdvert?)
}

@MainActor @Observable final class DeviceFinder {
    private(set) var found: [DeviceAdvert]
    private(set) var problem: Problem?     // .browserWaiting / .browserFailed
    func start(); func stop()
}

extension AppModel {
    var presenceRole: DeviceRole                 // .camera(station) かつ station.phase == .running → .camera、.viewer → .viewer、ほか → .idle
    var isWatchingLive: Bool { get set }         // ViewerListView が session の有無で入れる
    var myAdvert: DeviceAdvert?                  // 鍵が無ければ nil。名前は DeviceName.tidy(UserDefaults の値)
    static func shouldAdvertise(role: DeviceRole, isWatchingLive: Bool, inBackground: Bool) -> Bool
    func refreshPresence(inBackground: Bool)     // myAdvert と shouldAdvertise から beacon.set を呼ぶ
}
```

- [ ] **Step 1: 失敗するテストを書く** — `testShouldAdvertise`: 前面ではどの役割も true。背面では `.camera` → true、`.viewer` で `isWatchingLive` → true、`.viewer` で見ていない → false、`.idle` → false。
- [ ] **Step 2: 走らせて失敗を確かめる**
- [ ] **Step 3: `PresenceBeacon`**: `NWListener(using: .udp)`（実機だけ `includePeerToPeer = true`）、`service = NWListener.Service(name: advert.deviceID, type: serviceType, domain: nil, txtRecord: NWTXTRecord(advert.txt))`、`newConnectionHandler` は相手を `cancel()` するだけ。失敗しても落ちない・何も出さない（DEBUG で `NSLog("[Uchidake] presence …")`）。
- [ ] **Step 4: `DeviceFinder`**: `NWBrowser(for: .bonjourWithTXTRecord(type: PresenceBeacon.serviceType, domain: nil))`。結果の `.bonjour(record)` を `DeviceAdvert(txt: record.dictionary)` にして `found` へ。状態の扱いは `CameraFinder` と同じ。
- [ ] **Step 5: `AppModel` に上の extension の中身と `beacon` を足す。`RootView` で `@Environment(\.scenePhase)` を見て、`onAppear` と、`model.presenceRole`・`model.isWatchingLive`・`model.hasKey`・`scenePhase` の `onChange` で `model.refreshPresence(inBackground: scenePhase == .background)` を呼ぶ。`ViewerListView` は `session` の変化で `model.isWatchingLive` を入れ、`backHome()` で false に戻す。`AppModel.defaultCameraName` は `DeviceName.fallback` に置き換え、`startCamera` の名前の整え方は `DeviceName.tidy` を使う**
- [ ] **Step 6: `Info.plist` と `project.yml` の `NSBonjourServices` に `_uchidake-here._udp` を足す。`NSLocalNetworkUsageDescription` を「家の中にあるカメラと映像を見る端末をつなぐため、また家の中の端末の一覧を出すために、ローカルネットワークを使用します。」に変え、`InfoPlist.xcstrings` の英語も直す**
- [ ] **Step 7: `scripts/check.sh --ios` が通る**
- [ ] **Step 8: コミット**（`Advertise device presence and role over Bonjour`）

### Task 3: ホーム・カメラを始める前の画面・設定画面

**Files:**
- Modify: `Uchidake/Views/HomeView.swift`、`Uchidake/Views/PairingViews.swift`、`Uchidake/Views/ViewerViews.swift`、`Uchidake/Localizable.xcstrings`
- Create: `Uchidake/Views/CameraPrepView.swift`、`Uchidake/Views/SettingsView.swift`

**Interfaces — Consumes:** `DeviceFinder`、`DeviceRoster.entries(me:found:)`、`AppModel.myAdvert`、`AppModel.refreshPresence(inBackground:)`、`DeviceName`、既存の `PairingCodeView(isFirstDevice:)`・`FamilyPlanView()`・`model.startCamera(name:)`・`model.startViewer()`・`model.resetKey()`。

- [ ] **Step 1: `HomeView`** — 見出し、設定直後の `nextStepCard`、「この iPhone をどちらで使いますか？」（iPad では「この iPad を…」。`UIDevice.current.userInterfaceIdiom` で分ける）、同じ大きさのボタン 2 つ（`video.fill`「カメラにする」/「見守りたい場所に置く端末」、`eye.fill`「映像を見る」/「手元で様子を確認する端末」）、右上の歯車（`gearshape.fill`、`accessibilityLabel("設定")`）。カード 4 枚と「設定をやり直す」は消す。1 台目の直後に QR コードを自動で出す動きは残す。`nextStepCard` の文面: 「見守りたい場所に置く端末で「カメラにする」を、手元の端末で「映像を見る」を押してください。」「ほかの端末をつなぐときは、右上の設定から QR コードを表示します。」
- [ ] **Step 2: `CameraPrepView`**（シート）— 説明「使っていない iPhone を、見守りたい場所に置きます。充電しながら、アプリを開いたままにしてください。」、名前の入力欄（`@AppStorage(DeviceName.storageKey)`、プレースホルダ「この端末の名前（例: リビング）」）、「カメラを始める」（シートを閉じて `model.startCamera(name:)`）、「やめる」。
- [ ] **Step 3: `SettingsView`**（シート、1 枚のスクロール、`Theme` の配色）— 上から: 「この端末の名前」（入力欄 +「見守る場所や使う人の名前を付けると、一覧で見分けられます。」。`onSubmit` と `onDisappear` で `model.refreshPresence(inBackground: false)`）/「家の端末」（`DeviceRoster.entries` の行。自分には「この端末」、役割は `video.fill`「カメラ」・`eye.fill`「ディスプレイ」・`iphone`「待機中」。ほかに 1 台も無ければ「ほかの端末は見つかっていません。同じ Wi-Fi で、アプリを開いている端末だけが出ます。」、下に「アプリを開いている端末だけが出ます」、`finder.problem` があればその文）/「端末を追加」/「家族プラン」/「設定をやり直す」（いまのホームの文面と確認ダイアログをそのまま移す）。`onAppear` で `finder.start()`、`onDisappear` で `finder.stop()`。自分の行の名前は、入力中の値を `DeviceName.tidy` したもの。
- [ ] **Step 4: 文言** — `PairingViews.swift` の「「端末を追加」を押し」2 か所を「設定の「端末を追加」を押し」に、`ViewerViews.swift` の「「カメラを始める」を押してください」を「「カメラにする」を押して、カメラを始めてください」に直す。`Localizable.xcstrings` に、足した・変えた文言の英語を入れ、使わなくなったキーを消す。
- [ ] **Step 5: `xcodegen generate` → `scripts/check.sh --ios` が通る**
- [ ] **Step 6: シミュレータ 2 台で確かめる**（同じ `-autoKey`）: A を `-autoRole camera -autoName リビング`、B は役割なしで起動 → B のホームに二択だけが出る → 歯車 → 一覧に「この端末・待機中」と「リビング・カメラ」。B を `-autoRole viewer` で起動し直し、3 台目か A 側のログで役割 `v` の広告を確かめる。スクリーンショットを残す。
- [ ] **Step 7: コミット**（`Rework home into two choices and add settings with device list`）

### Task 4: 仕様書とサイト

**Files:**
- Modify: `docs/spec.md`、`site/index.html`、`site/en/index.html`、`site/privacy.html`、`site/en/privacy.html`、`docs/app-store.md`（該当があれば）

- [ ] **Step 1: `docs/spec.md`** — 2 章（端末の名前は 1 つ、カメラにしたときもこの名前）、3 章（`_uchidake-here._udp`、TXT の `f`/`i`/`n`/`m`、背面に回ったときの決まり）、4 章「守れないこと」（アプリを開いているあいだ、端末の名前と役割が流れる。組の目印を写せば一覧に偽の端末を出せるが、つながらないし映像も見られない）、QR コードの文（「設定の「端末を追加」」）、10 章（一覧はアプリを開いている端末だけ。消えた端末の広告がしばらく残ることがある）。
- [ ] **Step 2: サイト** — 使い方のボタン名（「カメラにする」「映像を見る」）を直す。プライバシーポリシーに、家の中のネットワークに流れるものを書いた箇所があれば、端末の名前と役割を足す（日本語・英語）。`scripts/capture_screenshots.sh` がホームの見た目に頼っていないことを読んで確かめる。
- [ ] **Step 3: `scripts/check.sh` が通る**
- [ ] **Step 4: コミット**（`Update spec and site for device list and new home`）
