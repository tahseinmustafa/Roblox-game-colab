# 12. Monetization plan

**Rule: nothing sold changes combat, production, research speed, generals' skills or match outcome.** Everything for sale is cosmetic, social or convenience outside the match. This is the main lesson from paid 3-star generals in existing Roblox WW2 games.

Prices below are starting guesses, not researched price points. Roblox platform facts are from the Creator Hub pages listed under [Sources](#sources), read on 2026-11-26; recheck them before launch, because several programs changed in 2025 and 2026.

## Roblox revenue streams we use

| Stream | Roblox product type | What we sell | Notes |
|---|---|---|---|
| Permanent cosmetics | Pass (one-time) | Bundles: counter styles, map themes, titles | Roblox states creators earn 70% of Robux spent on their own passes sold in their game |
| Shop items | Developer product (repeatable) | Single skins, camo, portraits, gifts for friends | We store ownership ourselves in DataStore; repeat purchases allowed |
| Season pass | Developer product, once per season | Premium track of cosmetics; free track for everyone | Season length about 8 to 10 weeks (guess) |
| Monthly club | Subscription | Monthly cosmetic drop plus a title | Terms in [growth.md section 7](growth.md#7-monetization-plan-additions-to-12-monetizationmd); recommended later, not at launch |
| Private servers | Roblox private servers | Friend-group matches with custom rules | Roblox Plus subscribers get paid private servers free; see below |
| Engagement | Creator Rewards (automatic) | Nothing to sell: long, fun sessions pay | Replaces the old Premium Payouts |

Not planned at launch: ads (immersive or rewarded video). If added later, rewards must stay cosmetic.

## Catalog for launch (draft)

| Item | Type | Price (guess) | Contents |
|---|---|---|---|
| Commander's Pack | Pass | 249 R$ | Brass counter style, "Old Paper" map theme, title "Commander", war-room trophy |
| Extra scenario slots | Pass | 99 R$ | 5 more saved Custom lobby presets |
| Voice pack (each) | Pass | 149 R$ | Alternative voice set; only once the DIY voice pipeline works ([11](11-art-audio-licensing.md#voice-lines-diy)) |
| Unit skin | Developer product | 50 to 150 R$ | One camo or model skin for one unit type |
| Regional counter style (each) | Pass | about 50 R$ | One map-counter style, e.g. Western, Eastern (Soviet-style), Asian. Free for everyone: NATO symbols and Simple text labels, switchable in settings |
| General portrait / uniform | Developer product | 50 to 100 R$ | Looks only, never skill |
| Gift a cosmetic | Developer product | Same as item | Sends a shop item to a friend |
| Season premium track | Developer product | 399 R$ per season | Cosmetics and titles unlocked by playing that season |
| War Room Club | Subscription | Later; see growth.md section 7 for price tiers | Monthly cosmetic plus title |

Free players earn cosmetics through match XP and the free season track, so the shop is optional.

## Roblox programs that affect the plan

**Creator Rewards (replaces Premium Payouts).** Roblox deprecated Engagement-Based Payouts on July 24, 2025 and replaced it with Creator Rewards. Daily Engagement pays 5 Robux per day for each "Active Spender" who plays our game for 10+ minutes, when it is one of the first three experiences they open that day. Audience Expansion pays 35% on the first $100 of qualifying purchases by new or returning Roblox users we bring in, for an experience that keeps 100+ average DAU for 60 days. Earned Robux are held for 60 days.
- Design impact: our 30 to 90 minute matches clear the 10-minute mark naturally. A fast lobby-to-match start, Blitz mode and daily reasons to return (season challenges) matter more than aggressive selling.

**Roblox Plus.** A user subscription with discounts (10%, rising to 20% from month 3) that Roblox subsidizes, so our earnings per purchase do not drop. Creators also earn: 250 Robux per month for up to three months for a Plus signup prompted from our game; up to 100 Robux per subscriber who spends 60+ minutes a month in our paid private server; 10% of Robux transfers made through our game.
- Design impact: offer paid private servers (friend groups are core to this game), and never hard-code prices in UI.

**Regional pricing.** Lowers prices by economic region, never more than 70% below the default and never above it. On by default for passes; developer products need manual opt-in after dynamic pricing and price-level checks are in place.

**Price optimization.** Roblox tests prices automatically, but only for games with about 60,000 transactions in 30 days. Not relevant at launch; build for it anyway (dynamic prices).

**Pass free trials.** From December 2, 2026, passes can offer a one-session free trial. Useful for cosmetic bundles: players see the brass counters in a real match.

## Implementation rules
1. Read every displayed price at runtime (`MarketplaceService:GetProductInfo` or equivalent). Never hard-code prices, so regional pricing, Plus discounts and price optimization show correctly.
2. Developer products: handle `ProcessReceipt` on the server, save the purchase to DataStore first, return `PurchaseGranted` only after saving, otherwise `NotProcessedYet`. Make it idempotent (keyed by purchase ID).
3. Passes: check ownership on join and after purchase; grant permanent items only after ownership is confirmed (matters for free trials).
4. All purchase prompts are client UI; all granting is server-side.
5. Shop opens from the lobby and post-match screen only, never mid-battle.

## Counter styles stay cosmetic
Unit counter styles (`src/client/MapView/CounterStyles.luau`) only change how the unit-type symbol is drawn and the symbol box colors. Every style must show the same information as the free ones: nation color, unit type, division count, strength and organization bars, battle, retreat and selection states. A paid style is added to the list with its `passId`; the toggle only offers styles whose pass the player owns. Regional style art must be original (no copied national symbol sets or insignia from other games).

## What we do not sell
Paid nations, paid generals or traits, paid tech, paid speed-ups, paid manpower or IP, loot boxes or any paid random items (Roblox odds-disclosure and regional rules also apply; see growth.md section 7).

## Sources
Read on 2026-11-26:
- Passes: https://create.roblox.com/docs/production/monetization/passes
- Developer products: https://create.roblox.com/docs/production/monetization/developer-products
- Engagement-based payouts (deprecated notice): https://create.roblox.com/docs/production/monetization/engagement-based-payouts
- Creator Rewards: https://create.roblox.com/docs/creator-rewards
- Roblox Plus: https://create.roblox.com/docs/en-us/production/monetization/roblox-plus.md
- Price optimization: https://create.roblox.com/docs/production/monetization/price-optimization
- Regional pricing: https://create.roblox.com/docs/production/monetization/regional-pricing
- Monetization overview (70% pass share, list of methods): https://create.roblox.com/docs/monetize-experiences

Subscription terms, paid-random-item rules and competitor price benchmarks are verified in [growth.md section 7](growth.md#7-monetization-plan-additions-to-12-monetizationmd). Not yet checked: revenue share for developer products and private servers.

> **Open question:** final prices, season length, and whether to launch the subscription at launch or later.
