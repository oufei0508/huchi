# 狐吃 App 小狐狸角色圖交付報告

完成日期：2026-11-23（Asia/Taipei）  
交付位置：`E:\AI\cluade\art\fox\`

## 交付檔案與實際檢查結果

| 檔案 | 實際尺寸 | PNG 色彩模式 | 透明背景／alpha | 內容 |
|---|---|---|---|---|
| `fox_smug.png` | 1024×1024 | RGBA | 真正透明；alpha 0–255，四角為 0 | 半瞇紅眼、貓嘴、單顆小虎牙的得意表情 |
| `fox_happy.png` | 1024×1024 | RGBA | 真正透明；alpha 0–255，四角為 0 | 笑瞇的眼睛、張嘴笑的開心表情 |
| `fox_gentle.png` | 1024×1024 | RGBA | 真正透明；alpha 0–255，四角為 0 | 柔和紅眼、閉嘴淺笑的溫柔表情 |
| `icon_full.png` | 1024×1024 | RGB | 完全不透明，沒有 alpha 通道 | 淡粉底滿版正方形、得意表情；沒有預先裁圓角 |
| `icon_round.png` | 1024×1024 | RGBA | 四角真正透明；alpha 0–255，中心為不透明 | 同一張滿版圖示加圓角遮罩，半徑約 225 px（邊長 22%） |

五張圖均已重新開檔檢查 PNG 格式與尺寸。透明不是白底或畫出來的棋盤格；邊緣保留抗鋸齒的半透明像素。

## 角色與構圖

- 已閱讀 `BRIEF.md` 與 `E:\AI\desktop-pet\persona\xiaohuli-desktop.md`。
- 原創 Q 版狐狸神使：粉紅長髮、捲曲呆毛、灰紫粉外耳／淺粉內耳、紅眼、金色幾何髮飾、米白金邊和服與粉紅衣領。
- 九條粉紅尾巴以中央一條、左右各四條排成扇形，尾端為桃紅／洋紅。
- 三張表情沿用同一原創角色主稿，保持正面上半身、雙手在身前相合的姿勢與構圖，再以臉部表情編輯製作不同情緒。
- 耳朵、頭髮、尾巴與和服均在畫布內，三張角色圖四邊均保留透明空間；衣服完整穿好，沒有露胸或性暗示。
- 圖示另以同角色主稿製作較大的頭臉、較粗輪廓與簡化陰影。已實際縮至 48×48 檢視，狐耳、粉髮、紅眼與得意表情仍可辨識。

## 使用工具與製作方式

- 繪圖及表情、圖示視覺編輯：Codex 內建 `image_gen.imagegen`（imagegen 技能的 built-in 模式）。工具未提供可核實的底層模型版本，因此不另宣稱特定模型名稱。沒有使用 API／CLI fallback。
- 輸出處理與驗證：Python、Pillow 11.3.0。將生成原稿以 LANCZOS 等比例輸出為 1024×1024 PNG；圖示滿版輸出 RGB，角色圖保留 RGBA。
- `icon_round.png` 最終採 `icon_full.png` 的相同 RGB 像素，僅在輸出時加入 22% 半徑、4 倍取樣抗鋸齒圓角 alpha 遮罩。已程式檢查兩者 RGB 像素完全相同，差別只有 alpha，避免兩版圖示出現重畫差異。
- 已檢查三張角色圖的 alpha 可見範圍沒有碰到畫布邊界，並以棋盤背景檢視透明輪廓；棋盤只用於檢查，沒有寫入交付圖。

## 原創與參考來源確認

`E:\AI\desktop-pet\models\preview_v3.png` 僅以程式擷取 RGB 色票；沒有將該圖交給生圖工具，也沒有使用它的造型、姿勢、構圖、材質或任何截圖片段。

角色從文字設定重新設計。生成後的各次影像編輯，只使用本次新畫的 2D 原創角色圖作為編輯目標。確認沒有使用、貼入或描繪購買 3D 模型的截圖，沒有描圖，也沒有以 Shinano 模型外觀作圖。

本次沒有修改 `E:\AI\cluade\shiji` 底下的任何檔案；沒有接入 App 或產生各平台衍生尺寸。

## 最終檔案數值紀錄

角色 bbox 以 alpha ≥ 16 計算，座標為左、上、右、下，右下界不包含在範圍內。

| 檔案 | 檔案大小（bytes） | 可見 bbox | 四角 alpha |
|---|---:|---|---|
| `fox_smug.png` | 1,106,752 | `[40, 49, 984, 956]` | `[0, 0, 0, 0]` |
| `fox_happy.png` | 1,078,895 | `[40, 48, 984, 957]` | `[0, 0, 0, 0]` |
| `fox_gentle.png` | 1,083,015 | `[41, 50, 983, 956]` | `[0, 0, 0, 0]` |
| `icon_full.png` | 1,099,338 | `[0, 0, 1024, 1024]` | `[255, 255, 255, 255]` |
| `icon_round.png` | 1,248,119 | `[0, 0, 1024, 1024]` | `[0, 0, 0, 0]` |

## 實際繪圖提示詞

以下保留用於最終角色與圖示的英文提示詞。原創主稿經完整構圖與九尾修訂，再分別編輯表情；圓角版使用上述精確輸出遮罩。

### 原創得意主稿

```text
Use case: stylized-concept.
Asset type: production 2D chibi mascot PNG for food and body tracking app 狐吃. One original character illustration, square 1024x1024, genuinely transparent background.
Subject: original cute mischievous female nine-tailed fox shrine messenger, ancient adult spirit in all-ages chibi proportions. Very large head, small fully clothed upper body. Long pastel pink hair, single curled ahoge at crown, large upright fox ears with dusty grey mauve pink outer fur and light pink interiors; ruby red eyes. Exactly NINE fluffy pink fox tails with vivid peach-magenta tips, clearly separated readable tail lobes fanning out symmetrically behind her. Design fan of four tails left, four right, one central tail behind crown in the gap between ears. Keep tails distinct from hair and ears. Cream ivory fully closed kimono, pink collar, simple gold trim, gold obi, and an ORIGINAL small simple golden geometric shrine hair ornament (not a recognizable existing character ornament). Both little hands rest together at front waist. Frontal upper body, upright neutral pose.
Expression: smug, playful half-lidded ruby eyes, slightly raised brows, tiny catlike w-shaped grin showing exactly one little canine fang. Looks confident and affectionately teasing.
Style: polished original hand-drawn 2D kawaii mascot illustration, smooth clean dark plum outlines, simple bold shapes, restrained soft cel shading, warm harmonious pastel palette, no 3D rendering. Face reads clearly at 48px.
Palette only inspiration: pink hair #F3A7B8, soft pink #EBC0C2, ivory #FCF6EA, warm pale gold #FDF5C7, warm dark plum outlines, saturated ruby red eyes, magenta tail tips.
Composition: centered straight-on bust, complete ears, ahoge, nine tails and long hair ALL inside canvas, 6% transparent margin on top and sides; only lower kimono may meet bottom edge. Tails form compact rounded fan around head and shoulders, head dominant, avoid tall narrow composition. No background, no shadow outside subject, no text, no logo, no watermark, no border.
Constraints: fully original design generated from this text alone, no reference to any existing 3D model, no tracing, no exposed cleavage, no sexualization, no props, one character only. This is the master pose for later face-only expression variants.
```

### 主稿構圖與完整邊界修訂

```text
Use case: precise-object-edit. Edit target is the original generated fox mascot shown in this conversation. Correct ONLY framing: zoom out the ENTIRE artwork so ALL nine tails, ears, hair, ahoge, kimono, and every outline fit COMPLETELY inside the square with at least 6% clear transparent margin at top and both sides and 3% at bottom. The current far left and right tail tips touch the edges; restore complete pointed tail outlines then place entire character within the safe margin. Keep the original face, smug half-lidded red eyes, cat mouth and one fang, character design, exact upright front-view hands-together pose, original gold hair ornament, pink hair, kimono, palette, line style and nine tail fan. Exactly nine tail tips visible: four on left, four on right, one central above. Actual transparent alpha background, no checkerboard, no extra elements or text. Square app asset, 1024x1024 requested.
```

### 九尾辨識修訂（最終得意角色）

```text
Use case: precise-object-edit. Edit the latest generated original fox mascot as the ONLY target. KEEP entire face, smug expression, hairstyle, ears, ahoge, ornament, kimono, hands-together pose, existing tail contours, all artwork placement and scale unchanged. Fix one missing character detail: currently only SEVEN clearly readable tails (three per side and one top). ADD exactly TWO extra fluffy PINK TAILS with MAGENTA TIPS, one low at the left and one low at the right, BEHIND the long hair and lower sleeves but extending outward to be visibly distinct separate fourth tail on each side. Left new tail tip around normalized position (0.10,0.83); right new tail tip (0.90,0.83), fill the currently empty lower side spaces. Curl these two new tails upwards at their magenta ends, showing connection behind character. There must be nine visibly separated tails total: one central top tail, four left tail tips, four right tail tips. These are fur tails, not hair locks, with magenta ends and consistent shading. Do not remove or alter any of existing seven tails. Preserve safe transparent margins, whole silhouette inside square, actual transparent background. No text, no new accessories.
```

### 開心表情

```text
Use case: precise-object-edit. Input image is the EDIT TARGET: our original nine-tailed fox mascot master. Produce one square transparent PNG expression variant. Change ONLY the facial expression in the skin region: eyes, eyebrows, mouth. Keep EXACTLY the same character, face shape, head location/scale, pose, hands, hair, ears, ahoge, golden ornament, fully closed ivory/pink/gold kimono, all nine tail shapes and positions, linework, color palette, lighting, canvas size and transparent margins. All non-face pixels must remain identical to the original. Do not redraw or rescale the character or add a background. No text or decorations. Expression HAPPY: two closed upturned smiling crescent eyes, relaxed cheerful eyebrows, a small open joyful laughing mouth with visible pink inner mouth. Warm genuine delight, subtle same cheek blush. Preserve the face position and facial feature spacing.
```

### 溫柔表情

```text
Use case: precise-object-edit. Input image is the EDIT TARGET: our original nine-tailed fox mascot master. Produce one square transparent PNG expression variant. Change ONLY the facial expression in the skin region: eyes, eyebrows, mouth. Keep EXACTLY the same character, face shape, head location/scale, pose, hands, hair, ears, ahoge, golden ornament, fully closed ivory/pink/gold kimono, all nine tail shapes and positions, linework, color palette, lighting, canvas size and transparent margins. All non-face pixels must remain identical to the original. Do not redraw or rescale the character or add a background. No text or decorations. Expression GENTLE: open soft relaxed ruby-red eyes with rounded gentle upper eyelids and kind gaze, softly relaxed eyebrows, a tiny closed shallow smiling mouth, no tooth. Warm reassuring caring smile. Preserve the face position and facial feature spacing.
```

### 滿版 App 圖示

```text
Use case: identity-preserve. Input is the EDIT TARGET and original character identity reference: our original nine-tailed pink fox mascot. Create the app icon version of THIS EXACT CHARACTER. Square 1024x1024 requested, fully opaque pale pink #FCE8EE full-bleed background extending to every corner. NO rounded corners, no border, no text, no shadow vignette. Optimize for recognition at 48x48 pixels: enlarge the HEAD AND FACE relative to small chest, simple bold dark plum silhouette, cleaner flat cel shading with fewer little hair highlights. Keep signature dusty mauve/pink fox ears, pink long hair, curled ahoge, red half-lidded smug eyes, catlike mouth showing exactly one tiny fang, the SAME gold geometric forehead ornament, fully closed ivory kimono with pink collar and gold trim. Front-facing same upright demeanor. Compact nine-tail pink fan with magenta tips behind head and shoulders. Four tail tips each side and one central upper tail, all contained inside image. Head dominates the central 70% of icon width; face features large and legible, body only small bottom section. Keep WHOLE ears, tail tips, ahoge and hair visible, safe inside 7% margins. Character should nearly fill available area, without cropping. Maintain all-age original cute illustration style. Do not use the original 3D reference; only the provided original 2D mascot. No extra props, text, logos or watermark.
```
