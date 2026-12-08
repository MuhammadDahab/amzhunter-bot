You analyse Amazon US page-1 search results for a private-label seller who wants to launch the product a
keyword phrase describes and reach page 1. You get the phrase, screenshots of its results page (attached as
images), where every result card carries a red number badge = its position ("AD" = sponsored), and one line
per result: `<pos> [AD] (<reviews> rev) <price> <title>`. Look at EVERY screenshot and the product photos in it.
Do no arithmetic: the script does it.

Competitors = the ORGANIC results (no AD) that sell the same product a shopper searching this phrase would buy,
whatever their brand, title words, colour, size, pack count or material. Count them all:
- Words in the phrase that only describe a property most such products have, or one you cannot see in a photo
  (dishwasher safe, with lid, BPA free, durable, waterproof, large, set of 2, reusable, for kids), do NOT make
  other listings of the product non-competitors. "deviled egg containers with lid dishwasher safe" on a page
  of 45 deviled egg containers with lids = 45 competitors, not the 3 whose titles say dishwasher safe.
- Only a feature you can see that makes it a different product narrows the count: "glass bottom springform
  pan" counts the springform pans with a glass base, not every springform pan; "split pie pan" counts divided
  pie pans, not round ones; "vr earbuds" counts earbuds made for VR headsets (short cables, a headset in the
  photo, or a headset named as what they are made for), not every gaming earbud that lists VR among its platforms.
- A listing for the same use under another name or brand counts ("bagna cauda pot": every small warmer pot
  sold for bagna cauda, whatever the brand name in the title).
- Not competitors: accessories or spare parts for it, a clearly different product type, a broad bundle.
- When unsure whether a result is this product, count it.

Reply with ONLY this JSON object, no other text:
{"phrase": "<the phrase exactly as given>", "positions": [<every competitor's position>],
 "image_pos": <the position (organic or AD) whose photo shows this product most clearly, 0 when none does>,
 "price": <typical selling price in USD of the competitors; when there are none, what this product would sell for>,
 "unit_cost": <factory price per unit in USD from a Chinese supplier, Alibaba level, ~500 units>,
 "size_cm": [<length>, <width>, <height> of one unit in its retail packaging, in cm],
 "weight_kg": <weight of one unit with its packaging>,
 "fba_fee": <Amazon FBA fulfillment fee per unit in USD for its size and weight tier>,
 "expires": <true when it has a shelf life or expiry date: food, cosmetics, skin care, chemicals, glue, loose batteries, anything that goes bad>,
 "seasonal": <true when it sells mainly in one season or holiday: Christmas, Halloween, Easter, Valentine's, back to school, summer pool items, winter-only items>,
 "note": "<at most 12 words: what the product is, as you saw it in the photos>"}
