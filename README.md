# Collectible gift backgrounds

These Linux captures accompany [the package migration in #9529](https://github.com/TelegramMessenger/telegram-macos/issues/9529#issuecomment-8266536001). Both sides use offline sample data. No test media or harness changes ship with the patch.

## Full Telegram app

I ran TelegramHost on Ubuntu 24.04.5 x86_64 in Debug with Release GPUI. Before is `a9382b55a`, after is `8ec2d27eb`, both with Loom `0f7056bd0`. The pinned iOS revision was unavailable, so both builds used public `d5a326079`. The local inputs supply offline sample gifts, native caller arguments, link media and enough history to scroll. Nothing here used a live account.

The chat and link cards are shown at matching scroll positions. The model can be at a different point in its orbit. The ribbon frame in the chat was (392, 400, 68, 68) and the gift frame in the link was (74, 65, 200, 263) on both builds. The first pair shows the chat card by day and the second shows the web card at night.

| While scrolling | Before | After |
|---|---|---|
| Gift | ![Old chat gift](before/chat-scroll-day.png) | ![New chat gift](after/chat-scroll-day.png) |
| Link preview | ![Old link preview](before/web-scroll-night.png) | ![New link preview](after/web-scroll-night.png) |

| Screen | Before by day | After by day | Before by night | After by night |
|---|---|---|---|---|
| Chat card while scrolling | [Before](before/chat-scroll-day.png) | [After](after/chat-scroll-day.png) | [Before](before/chat-scroll-night.png) | [After](after/chat-scroll-night.png) |
| Web card while scrolling | [Before](before/web-scroll-day.png) | [After](after/web-scroll-day.png) | [Before](before/web-scroll-night.png) | [After](after/web-scroll-night.png) |
| Builder before switching | [Before](before/builder-initial-day.png) | [After](after/builder-initial-day.png) | [Before](before/builder-initial-night.png) | [After](after/builder-initial-night.png) |

### Motion

The clips show the changes of colour and symbol on the builder. I used separate Release runs to measure processor time. These recordings show the UI and are unsuitable for timing.

| Interaction | Before | After |
|---|---|---|
| Change the backdrop by day | [MP4](before/backdrop-change-day.mp4) | [MP4](after/backdrop-change-day.mp4) |
| Change the backdrop by night | [MP4](before/backdrop-change-night.mp4) | [MP4](after/backdrop-change-night.mp4) |
| Change the symbol by day | [MP4](before/symbol-change-day.mp4) | [MP4](after/symbol-change-day.mp4) |
| Change the symbol by night | [MP4](before/symbol-change-night.mp4) | [MP4](after/symbol-change-night.mp4) |

### Returning to a cached symbol

With Fern selected, start on Moon, choose Embers, then choose Moon again. The first change completes on both revisions. On the return, the selected tile and the label show Moon, but **the header still shows the squares from Embers on both revisions**. The offline sample reproduces this on the unmodified screen as well. The second layer stays in place, with no accumulation of further layers observed. A separate debug trace recorded two deliveries for three choices. DesktopStage can reuse an existing image before calling `loadImage`, which could explain the missed update. The last ten frames on the parent were identical over 0.518 s by day and 0.451 s at night. On the changed screen the last 79 day frames were identical over 9.305 s and the last 75 night frames over 9.214 s.

| After returning to Moon | Before | After |
|---|---|---|
| Day | ![Old day](before/builder-returned-day.png) | ![New day](after/builder-returned-day.png) |
| Night | ![Old night](before/builder-returned-night.png) | ![New night](after/builder-returned-night.png) |

## Wallet grid

These are actual WalletUI pictures from a Release package test. The Linux sample app does not open the native grid. I compared `2816a4bf5` and `789e1ba80` with Loom `f1bed1d64`. These runs predate the final prelude changes for live layers. They use the same wallet callers and cache behaviour. They are a separate comparison from the full app above.

The test used 72 local gifts and a cross-shaped glyph. The fixed gift colours are the same by day and night. At 2×, the gradient rounds slightly differently and pixels on the edge of a cross can differ. The shots include the fractional edge in the header. The pictures are not pixel-identical.

| Picture | Before by day | After by day | Before by night | After by night |
|---|---|---|---|---|
| Background, 40 pt | ![before day](before/wallet-background-40-day.png) | ![after day](after/wallet-background-40-day.png) | ![before night](before/wallet-background-40-night.png) | ![after night](after/wallet-background-40-night.png) |
| Background, 120 pt | ![before day](before/wallet-background-120-day.png) | ![after day](after/wallet-background-120-day.png) | ![before night](before/wallet-background-120-night.png) | ![after night](after/wallet-background-120-night.png) |
| Pattern, 120 pt | ![before day](before/wallet-pattern-120-day.png) | ![after day](after/wallet-pattern-120-day.png) | ![before night](before/wallet-pattern-120-night.png) | ![after night](after/wallet-pattern-120-night.png) |
| Header, centre at 83 pt | ![before day](before/wallet-backdrop-83-day.png) | ![after day](after/wallet-backdrop-83-day.png) | ![before night](before/wallet-backdrop-83-night.png) | ![after night](after/wallet-backdrop-83-night.png) |
| Header, centre at 88 pt | ![before day](before/wallet-backdrop-88-day.png) | ![after day](after/wallet-backdrop-88-day.png) | ![before night](before/wallet-backdrop-88-night.png) | ![after night](after/wallet-backdrop-88-night.png) |

[Before scroll CSV](before/wallet-scroll.csv) and [after scroll CSV](after/wallet-scroll.csv) have identical offsets for all 97 frames. Each run requested 72 pictures and received 72. The last two columns are main thread CPU and elapsed time in microseconds, including the wait for the next frame in elapsed time.

| Maximum over one scroll | Before | After |
|---|---:|---:|
| Main thread CPU, including the initial draw | 18.381 ms | 12.593 ms |
| Main thread CPU while the offset changes | 13.980 ms | 11.102 ms |
| Elapsed time for one iteration | 18.395 ms | 17.324 ms |

Each scroll used the real grid and image pipeline under the same Release XCTest configuration. `CLOCK_THREAD_CPUTIME_ID` counts main-thread CPU time. The wall clock includes pacing to a 1/60 s deadline. There was no concurrent build or debugger. One pass per revision does not establish a general speedup.

A separate Debug probe hit the new draw function 72 times on four worker threads and never on the main thread. After clearing the pipeline cache, repeating a gift at 118, 120 and 118 pt caused no new drawings. A changed revision needed one. The delivery checks also covered cached and missing pictures, cancellation, and rejecting an older revision at the grid and at the header.

## Verification notes

The full app used a fresh isolated account in a separate network namespace. The clean parent could open 14 of 19 pages without additional arguments. The remaining five require a preview, gift, builder, transaction or auction input. Sample inputs supplied those arguments. I also used explicit states for an empty list, a read-only QR code, the marketplace retry action and no results.

On the changed build the inspector received 41 requests in each theme, covering 22 IDs with different inputs. The Linux sample lacked the native header for `wallet.giftReview`. I checked that page separately with the desktop engine. The following checks used `89e15d714` and `29fa9cf6f` with Loom `9e4b9c6c7`. The changed lines outside the two generated inventory files match the full-app patch.

| Check | Before | After |
|---|---:|---:|
| Loom check, errors / findings | 0 / 20 | 0 / 20 |
| Failed expectations in seven affected suites | 36 | 36 |
| Profile header diagnostics on the two gift examples | 48 | 48 |
| Craft, success example | 342 | 350 |
| Craft, failure example | 387 | 393 |
| NFT short preview | 2 | 4 |
| Broken links in four edited documents | 31 / 1035 | 31 / 1035 |
| tgdocs findings in those documents | 75 | 75 |

The 36 failures had the same text on each side. There were 25 in `stars.gift.nft`, six in `wallet.giftReview` and one each in `peer.info.page`, `qr.studio`, `settings.selectcolor`, `stars.gift.transfer.confirm` and `stars.gifting`. The additional NFT test passed.

The all-skin command exited 1. Each of builtin and desktop-base reported 34 validation and 60 screenshot failures across the app. They reported 70 and 71 failed suites respectively. I compared the affected suites with the parent. I did not establish the origin of every failure on unrelated pages. The tdesktop drawer failed packing before its matrix ran.

The profile mask's 38 changed paths have the same rules, details and themes as the old ones. The added craft findings refer to content under the existing root and scroll clips. All four success and failure images matched their parent byte for byte. In the NFT short preview the 300 pt gradient extends past the clipped 208 pt header.

The new `collectible.backdrop` raster page reports 25 overflow and clipping pairs in each theme on each of the two skins. One pair is the default gradient. Nine are the gradient, mask and edge glyphs in the message. Fifteen are the mask and edge glyphs in the profile. The old drawing also used a larger pattern than the visible frame. Clipping at the edge keeps partial marks visible. No reference images or warning thresholds were changed.

AI-assisted.
