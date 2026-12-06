# 12. Monetization plan

**The one rule: money buys looks, never wins.** Nothing sold changes combat, production, research, generals, supply, map knowledge or match speed. Two players with the same nation, the same orders and the same luck get the same result, whatever they spent.

This page replaces the first draft from PR #1. It keeps that draft's rules and adds: exactly how paid skins differ from free ones, counter styles, bundles, and every other non-pay-to-win way we can earn. Prices are starting guesses to test, not researched price points (competitor prices are in [growth.md section 7.2](growth.md#72-price-benchmarks-from-competitors)). Roblox platform facts link to the Creator Hub page they came from, read on 2026-11-27; recheck before launch.

## Hard limits (from Tahsien)

| Limit | What it means for the shop |
|---|---|
| No paywalled generals | Every general and admiral is free. We sell portraits, uniforms and name plates only, never skills or traits ([06](06-generals.md)). |
| Nothing affects combat | Skins keep the same size, outline, stats and hit area as the free model. No "premium" unit types, nations, tech, manpower or IP for sale. |
| No time manipulation in live matches | No speed-ups, pause passes or speed votes for sale. Private servers also run at the fixed game speed. |
| PvP, 20+ players per server | Every cosmetic must fit the performance budget for a crowded map. Other players' skins drop to the free look on low graphics settings. |
| No paid random items | No crates, spins or mystery boxes. Every item shows exactly what you get before you pay. |

---

## 1. Free skins vs paid skins

### What everyone gets free

- **Models:** the free low-poly packs we already process (winyunq tanks, vehicles and ships, Coynese and MesEnes aircraft, our own trains and infantry). See `tools/models/README.md` and [asset-sourcing.md](asset-sourcing.md) (PR #20).
- **Paint:** four schemes for land units: olive, grey, sand and winter. Ships, aircraft and buildings have one scheme for now.
- **Faction colour:** your nation's colour is tinted onto the unit's markings (stripes and panels), so everyone can tell whose unit it is at a glance.
- **Generic names:** "Medium tank", "Heavy cruiser", "Fighter".
- **Earnable extras:** a few extra camo patterns unlock by playing (match XP and the free season track), so free players also show off.

### What paid skins add

| | Free base skin | Paid skin |
|---|---|---|
| Model | Generic low-poly unit | Higher-detail model of a real historical variant (for example a named heavy tank instead of "Heavy tank"), from bought model packs |
| Paint | Olive, grey, sand or winter | Historical camo patterns (e.g. three-tone, disruptive, winter whitewash) |
| Markings | Faction colour stripes | Faction colour **plus** national-style insignia, turret numbers, unit badges |
| Kill marks | None | Small marks painted on as that unit wins battles in the match |
| Weathering | Clean | Mud, dust, snow and battle damage that build up during the match |
| Mini battles | Basic animations | Extra animations and effects (muzzle flash, crew, exhaust smoke, wreck effect) |
| Sound | Shared sound set | Own engine or gun sound (optional, later) |
| Stats, size, outline, hit area | Same | **Same** |

### Fairness rules for every skin

1. **Same footprint.** A paid model has the same size and silhouette class as the free one, so it is no harder to spot or click.
2. **Faction colour always shows.** No camo may hide or replace the faction colour on markings and the selection outline.
3. **Counters do not change.** The map counter shows the same information whatever skin the unit wears.
4. **Everyone sees your skin.** That is why people buy them. A settings toggle "Show other players' skins" (default on) and an automatic switch to free looks on low graphics protect performance in 20+ player matches.
5. **Same performance budget.** Paid models must stay under the same triangle and texture limits as the free models (the model pipeline already checks the 20,000-triangle mesh limit).

### Skin tiers and prices (guesses)

| Tier | What it is | Price |
|---|---|---|
| Camo | New paint pattern on the free model, one unit type | 49 to 99 R$ |
| Veteran | Historical variant model + camo + insignia, one unit type | 149 to 249 R$ |
| Elite | Veteran plus weathering, kill marks and extra battle effects | 299 to 449 R$ |
| Prestige | Top-end set for one branch (for example gold-trim command tanks, a full themed fleet) | 799 to 999 R$ |

### Finish tiers (prestige, like Countryball Conquest's material skins)

A "finish" is a special surface applied to all of a player's units of one branch, sold as a permanent pass. Same models, same stats, faction colour still on the markings.

| Finish | Look | Price (guess) |
|---|---|---|
| Bronze | Dark bronze, like a war memorial | 249 R$ |
| Silver | Polished parade steel | 499 R$ |
| Gold | Gold trim and plating | 999 R$ |
| Field Marshal | Top tier: animated gold and black parade finish with a unique banner | 2,499 to 4,999 R$ |

Judgment: keep finishes in metal and parade styles rather than gems, so they still fit the gritty map. Bright finishes make a unit easier to spot, which is a disadvantage, not an advantage, so they stay fair.

Production note: paid tiers need bought model packs. Buy for the most-used units first (main battle tank, fighter, battleship, infantry uniform), and only after free models are in the game.

---

## 2. Counter styles

| Style | Price |
|---|---|
| NATO symbols | Free |
| Simple symbols | Free |
| Regional styles (German, Soviet, British, American, Japanese, Italian, French) | About 50 R$ each |
| All regional styles bundle | About 249 R$ |

- Your chosen style shows on **your** units, to everyone.
- For readability, any player can switch on "Use my counter style for everyone" in settings. That changes only their own screen.
- The information on a counter (type, size, strength bar, organisation) is identical in every style.

---

## 3. Bundles

| Bundle | Contents | Price (guess) |
|---|---|---|
| Starter pack | One Camo skin, one regional counter style, a title. One purchase per account, offered after the first finished match | 99 R$ |
| Nation skinpack | Historical camo for all of one nation's land units, permanent. Same pattern and price as Countryball Conquest's skinpacks | 99 R$ each (pass) |
| Nation Veteran pack | Veteran skins for one nation's main tank, fighter and ship + that nation's counter style | 499 R$ (about 30% off buying separately) |
| Branch pack | Armour, Air or Navy: Veteran skins across several nations for that branch | 599 R$ |
| Commander's Pack | Brass counter style, "Old Paper" map theme, title "Commander", war-room trophy (from the first draft) | 249 R$ |
| Event pack | Themed set sold for a real event window (e.g. winter, an anniversary), comes back in later years | 199 to 399 R$ |

Event items may be sold for a limited window, but the shop never uses fake countdowns or pressure messages (see section 8, younger players).

---

## 4. Other ways to earn (all cosmetic, social or convenience)

| Idea | How it works | Roblox product | Price (guess) | When |
|---|---|---|---|---|
| Season pass | Free track for everyone, premium track of skins, titles and emotes unlocked by playing that season. No combat rewards, no XP boosts | Developer product, once per season | 399 R$ per season of about 8 to 10 weeks | Month 2 to 3 after launch |
| Private servers | Friend groups and clans run their own matches: choose map, nations, AI difficulty, house rules. **Game speed stays fixed.** | Private servers (monthly) | 99 to 199 R$ a month | Launch |
| Supporter pass | "Supporter" title, name colour in the lobby, a thank-you trophy. Nothing else | Pass | 99 R$ (also a 499 R$ "Patron" tier) | Launch |
| Map themes | Personal map look: Old Paper, Blueprint, Night Ops. Only changes your own screen | Pass | 99 to 149 R$ each | Launch |
| Generals' looks | Portraits, uniforms, name plates. Never skills | Developer product | 49 to 99 R$ | Launch |
| Emotes | Your avatar walks on the map, so salutes, flag waves and victory poses in the lobby and the map view | Developer product | 49 to 99 R$ | After launch |
| Voice packs | Alternative advisor and announcer voices (once our own voice lines work, [11](11-art-audio-licensing.md#voice-lines-diy)) | Pass | 149 R$ each | Later |
| Music packs | Extra soundtrack for your own client | Pass | 99 R$ | Later |
| Victory screens | Custom end-of-match animation and banner shown to the lobby | Developer product | 99 to 199 R$ | After launch |
| Regiment banners | Clan banner and badge shown next to members' names | Developer product | 149 R$ | After clans exist |
| Gifting | Buy any shop item for a friend | Developer product | Same as item | Launch |
| War Room Club | Monthly cosmetic drop, a title, 10% off the shop | Subscription | See [growth.md 7.1](growth.md#71-revenue-streams-and-verified-terms) for allowed prices | Once there is a monthly content drop |
| Avatar items | WW2-style helmets, caps and jackets players can wear on their Roblox avatar everywhere | Avatar items (UGC) sold in-game | 75 to 150 R$ | Later |
| Rewarded video ads | Watch an optional ad for a free cosmetic from the shop rotation (Roblox requires the reward to be a normal shop item) | Rewarded video | Free to player | Later, once we reach Roblox's visitor minimum |
| Lobby billboards | Roblox-served ads on boards in the war-room lobby only, never on the battle map | Immersive ads | Free to player | Later, once we reach Roblox's visitor minimum |
| Creator Rewards | Roblox pays us automatically when spending players play 10+ minutes | Automatic | n/a | Automatic |

### Ideas we rejected

| Idea | Why not |
|---|---|
| Paid generals, traits or skill resets | Hard limit: no paywalled generals |
| Speed-ups, pause passes, "skip timer" | Hard limit: no time manipulation |
| Paid nations or "premium" divisions | Changes who wins |
| Extra AI help, scouting, map reveal | Changes who wins |
| Crates, spins, mystery boxes | Random paid items; also hurts the "fair game" pitch |
| XP boosts | Grind-skipping; keeps the season fair for free players (could revisit for cosmetic-only tracks) |
| Paid entry to the game | Fewer players fill 20+ player servers; Roblox also does not allow paid access together with private servers (section 7) |
| Paid priority in queues | Feels unfair in PvP lobbies |

---

## 5. Compared with Countryball Conquest WW2's store

From a screenshot of its Roblox store page shared by Tahsien on 2026-11-27 (all items are passes, prices in Robux).

| Their item | Price | What we do |
|---|---|---|
| Nation skinpacks (America, Japan, Germany, Soviet Union, Britain, France, Spain, Poland, Turkey, Italy, Finland) | 99 each | **Adopt.** Same price, as our nation skinpack (section 3) |
| Sapphire, Ruby, Gold, Astral skins | 249, 499, 1,000, 4,999 | **Adopt the idea** as finish tiers with a WW2 look (section 1) |
| Generals packs (German, Soviet, Balkan, Americas, East Asian, Allied, Northern, Wildcard) | 99 each | **Reject.** Paywalled generals. All our generals are free; we sell portraits and uniforms only |
| 2x Focus Speed | 299 | **Reject.** Pay-to-win and time manipulation |
| 2x Research Speed | 499 | **Reject.** Pay-to-win and time manipulation |
| Extra Research Slot | 300 | **Reject.** Pay-to-win |
| Permanent 2x M… (name cut off in the screenshot) | 399 | **Reject.** Any permanent 2x gameplay boost is pay-to-win |
| VIP 2x EXP | 199 | **Reject** the XP boost. A VIP title with no boost fits our supporter pass |

The screenshot shows 28 passes; 13 of them are generals packs or boosts. We sell none of those, and we say so on the game page: "All generals free. Nothing in the shop wins battles."

---

## 6. Launch order

1. **Launch:** counter styles, starter pack, Commander's Pack, a 99 R$ nation skinpack for each major nation, Bronze and Silver finishes, generals' looks, map themes, supporter pass, private servers, gifting.
2. **Month 2 to 3:** first season pass, first Veteran skins (after buying model packs), emotes, victory screens.
3. **Later:** nation and branch packs, Elite and Prestige skins, voice packs, War Room Club subscription, avatar items, a test of rewarded ads.

Free players should be able to earn something every few matches, so the shop always feels optional.

---

## 7. Roblox rules that apply

| Topic | Rule (Fact) | Source |
|---|---|---|
| Passes | We keep 70% of Robux spent on our own passes; 10% affiliate fee on other creators' passes sold in our game | [Monetize your games](https://create.roblox.com/docs/monetize-experiences) |
| Pass free trials | From December 2, 2026, a pass can offer a one-session free trial, one per player per pass; off by default for new passes | [Passes](https://create.roblox.com/docs/production/monetization/passes) |
| Developer products | Price 1 to 1 billion Robux. Purchases go through `ProcessReceipt` on the server. Cross-game sales ended May 30, 2026 | [Developer products](https://create.roblox.com/docs/production/monetization/developer-products) |
| Private servers | Monthly subscription at a price we set, or free. Changing the price cancels all active subscriptions. Cannot be combined with paid access. Players under 13 may be blocked by parental settings. Roblox Plus members get paid private servers free and we still earn up to 100 Robux per member per month based on time spent | [Private servers](https://create.roblox.com/docs/production/monetization/private-servers) |
| Paid random items | Anything random bought directly or indirectly with Robux must show every outcome with odds summing to 100%; some regions require a non-random path (`PolicyService` field `ArePaidRandomItemsRestricted`). Earned random rewards are exempt | [Paid random items](https://create.roblox.com/docs/production/monetization/paid-random-items) |
| Avatar items sold in our game | Item creator gets 30%, the game owner gets 40%. Upload fee 80 Robux per item; uploading needs ID verification; 30-day escrow per purchase | [Marketplace fees](https://create.roblox.com/docs/marketplace/marketplace-fees-and-commissions) |
| Rewarded video ads | Publisher must be 13+, ID-verified, 2FA on. Game must be public, rated, and average 2,000+ unique visitors a month. Reward must be a developer product we normally sell, not random, not Robux. Paid per 1,000 impressions | [Rewarded video ads](https://create.roblox.com/docs/production/promotion/rewarded-video-ads) |
| Immersive ads | Same publisher and 2,000-visitor requirements. Paid per view or impression, on the 25th of the next month | [Immersive ads](https://create.roblox.com/docs/production/monetization/immersive-ads) |
| Creator Rewards | 5 Robux a day for each Active Spender (spent $9.99+ in 60 days) who plays us 10+ minutes as one of their first three games that day. Plus 35% of the first $100 new or returning users spend, if we bring them in and keep 100+ average DAU for 60 days. 60-day hold | [Creator Rewards](https://create.roblox.com/docs/creator-rewards) |
| Cashing out (DevEx) | $0.0038 per earned Robux (30,000 Robux = $114), minimum 30,000, must be 13+ with a tax form | [Developer Exchange](https://create.roblox.com/docs/production/monetization/developer-exchange) |
| Higher cash-out rate | $0.0054 per Robux for passes, developer products, subscriptions and private servers bought by US players verified 18+, from June 8, 2026, only if player characters are R15 human-shaped avatars 100% of the time | [U.S. 18+ rate](https://create.roblox.com/docs/production/monetization/18-plus-devex-rate) |

Kept from the first draft (read 2026-11-26, **not re-checked** on 2026-11-27):
- **Roblox Plus:** a player subscription with shop discounts that Roblox pays for, so our earnings per sale do not drop. We also earn for Plus signups prompted from our game. Source: https://create.roblox.com/docs/en-us/production/monetization/roblox-plus.md
- **Regional pricing:** lowers prices in cheaper regions, never more than 70% below the default. On by default for passes. Source: https://create.roblox.com/docs/production/monetization/regional-pricing
- **Price optimization:** Roblox tests prices automatically once a game has about 60,000 transactions in 30 days. Source: https://create.roblox.com/docs/production/monetization/price-optimization

What this means for us (judgment):
- Players control a walking avatar on the map. Keeping it a standard R15 avatar could qualify us for the higher cash-out rate; worth checking before we build any custom player character.
- Ads are blocked until about 2,000 unique visitors a month, so they are a later item anyway.
- Pick the private server price carefully before launch, because changing it cancels every active subscription.
- Not stated on the pages read: the revenue share for developer products, private servers and subscriptions. [growth.md 7.1](growth.md#71-revenue-streams-and-verified-terms) records 70% for subscriptions.

### What one sale is worth (example)

A 100 R$ pass: we keep 70 R$. At the standard rate, 70 R$ × $0.0038 ≈ $0.27. Roughly, every 1,000 R$ of pass sales is about $2.66 cashed out.

---

## 8. Younger players

Roblox has a help-centre page on promoting items to younger audiences, but it could not be read for this doc (the page refused automated access), so its exact rules are **not verified**. Until someone reads it, we follow these rules of our own (judgment, not Roblox policy):

- No fake countdowns, "only 2 left" messages or pop-ups that interrupt play.
- No purchase prompts mid-battle; the shop opens from the lobby and post-match screen only.
- Prices are always shown in Robux before the prompt.
- No "you are missing out" messages to players who have not bought.

Action before launch: read https://en.help.roblox.com/hc/en-us/articles/47965190783892-Promoting-Items-to-Younger-Audiences in a browser and update this section.

---

## 9. Build rules

1. Read every displayed price at runtime (`MarketplaceService:GetProductInfo` or equivalent). Never hard-code prices, so regional pricing, Plus discounts and price tests show correctly.
2. Developer products: handle `ProcessReceipt` on the server, check the user and product, save the purchase to DataStore first, return `PurchaseGranted` only after saving, otherwise `NotProcessedYet`. Key purchases by purchase ID so a retry never grants twice.
3. Passes: check ownership on join and after purchase; with free trials, grant the trial only for that session.
4. Purchase prompts are client UI; all granting happens on the server.
5. The shop opens from the lobby and the post-match screen only, never mid-battle.
6. One data field per cosmetic slot (unit type → skin ID). The simulation never reads it; only rendering does. This keeps skins out of combat by design.

## Sources

Read on 2026-11-27:
- https://create.roblox.com/docs/monetize-experiences
- https://create.roblox.com/docs/production/monetization/passes
- https://create.roblox.com/docs/production/monetization/developer-products
- https://create.roblox.com/docs/production/monetization/private-servers
- https://create.roblox.com/docs/production/monetization/paid-random-items
- https://create.roblox.com/docs/marketplace/marketplace-fees-and-commissions
- https://create.roblox.com/docs/monetize-avatar
- https://create.roblox.com/docs/production/promotion/rewarded-video-ads
- https://create.roblox.com/docs/production/monetization/immersive-ads
- https://create.roblox.com/docs/creator-rewards
- https://create.roblox.com/docs/production/monetization/developer-exchange
- https://create.roblox.com/docs/production/monetization/18-plus-devex-rate

Earlier sources (Roblox Plus, regional pricing, price optimization, subscriptions, competitor prices) are listed in the first draft's history and in [growth.md](growth.md#sources).

> **Open questions:** final prices; season length; private server price (hard to change later); whether the War Room Club launches with the game or later.
