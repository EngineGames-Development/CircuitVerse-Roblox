# Monetization

Principle: **Robux never buys engineering capability.** No mission, tier, rank, component physics or tool is
Robux-only. Sandbox benches give every component for free. Coins are earned by engineering work.

## Gamepasses (`Content/MonetizationConfig.luau`, all `id = 0` = disabled)

| Key | Name | Gives |
|---|---|---|
| premium_workshop | Premium Workshop | larger personal workshop, extra decoration space, second sandbox bench |
| extra_slots | Extra Project Slots | 6 → 24 project slots |
| vip_lounge | VIP Engineering Lounge | cosmetic lounge access |
| workshop_themes | Custom Workshop Themes | Walnut / Cleanroom / Retro themes |
| tool_skins | Cosmetic Tool Pack | alternative tool finishes |
| ui_themes | Premium UI Themes | extra interface colour themes |
| showcase_plus | Showcase Expansion | 3 more showcase pedestals |

## Developer products

| Key | Name | Grants |
|---|---|---|
| coins_small / coins_medium / coins_large | Coin Pouch / Crate / Vault | 500 / 1,500 / 4,000 coins |
| cosmetic_pack | Workshop Cosmetic Pack | plant, poster, neon sign |
| limited_pack | Founders Cosmetic Pack | gold iron, neon wires |
| event_pack | Event Cosmetic Pack | trophy shelf |

## Activating

1. Create the passes/products in the Creator Dashboard (or Open Cloud with `game-pass:write` /
   `developer-product:write`; these are money-related scopes, so ask the owner first).
2. Paste each numeric id into `MonetizationConfig.luau` and sync.
3. Test in a live test server (Studio purchases are simulated).

## Implementation

* Client calls `Shop.PromptPass` / `Shop.PromptProduct` with a key; the server refuses keys whose id is 0.
* `ProcessReceipt`: player present → profile loaded → PurchaseId already in `profile.receipts`? acknowledge.
  Otherwise grant in memory, append the id, **save the profile** (one UpdateAsync). Save fails → roll back and
  return `NotProcessedYet`.
* Passes are re-checked with `UserOwnsGamePassAsync` on join and after `PromptGamePassPurchaseFinished`.

Status: implemented, **not tested with real ids** (none exist yet).
