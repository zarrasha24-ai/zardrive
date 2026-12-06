# Native Food Screens in Flutter (Owner, 6 Dec 2026)

Owner: "I don't have StackFood code. Start in background ... migration app on beta for testing ... we will start at 12 AM ... collect all required data, screens and web copy screenshots."

## Goal
- The Zarrasha Rides app shows food screens built in Flutter, copied 1:1 from the zarrasha.store screens (same layout, colours, words, buttons).
- The app reads and writes data straight from admin.zarrasha.com (same API as zarrasha.store). It no longer needs zarrasha.store.
- zarrasha.store (React) stays for customers who visit from a URL.
- Same code for Android and iPhone.
- Beta first: built only in the beta app (com.zarrasha.one.beta, [only:one-beta]); live only after the owner says "publish".
- Customer app permissions stay: location (while in use) and notifications only. Rider apps are not touched.
- Google map rule: our own place names never drawn on Google's map.

## Stages
1. Collect: screenshot every zarrasha.store screen at phone size (signed out and signed in), list words and buttons per screen, map each screen to its admin API calls (admin-endpoints.txt).
2. Home, restaurant list, search, restaurant menu, item.
3. Cart, checkout, address with map, Quick Order form.
4. My Orders, order details, tracking, rate and review, complaints.
5. Account, sign in / sign up / password reset (one sign-in with ZarRide), wishlist.
6. Side-by-side check against the web screenshots at phone size, then beta APK for the owner.

## Screens on zarrasha.store (customer)
home, search, restaurant (list, latest, popular, type), restaurant/[id], categories, category/[id], cuisines, cuisines/[id], campaigns, checkout, quick-order, order, my-orders, my-order/[id], order-history, tracking, rate-and-review/[id], my-complaints, wishlist, account, info, interest, recently-view-restaurant, help-and-support, policy pages, peshawar.
