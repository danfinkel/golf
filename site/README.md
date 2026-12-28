# The promotion page

One HTML file, one stylesheet and a small script for the feedback form, with no
build step. To look at it, run
`python3 -m http.server` in this folder and open http://localhost:8000.

## Publishing

`.github/workflows/site.yml` publishes this folder to GitHub Pages whenever it
changes on `main`. Turn it on once: **Settings > Pages > Source > GitHub
Actions**. The page is at https://d-plane.com.

## The domain

d-plane.com is registered at Cloudflare. To connect it, or to move to another one:

1. In **Settings > Pages > Custom domain**, enter the domain and save. Do this
   before the DNS step, so nobody else can claim it.
2. At the registrar, add these records and remove any it put there itself:

   | Type | Name | Value |
   | --- | --- | --- |
   | A | @ | 185.199.108.153 |
   | A | @ | 185.199.109.153 |
   | A | @ | 185.199.110.153 |
   | A | @ | 185.199.111.153 |
   | CNAME | www | danfinkel.github.io |

   On Cloudflare, set each one to **DNS only**.
3. When GitHub offers it (up to a day), tick **Enforce HTTPS**.
4. For another domain, change the three full addresses at the top of `index.html`.
5. In App Store Connect, set the Marketing URL to the domain.

The old address redirects to the domain by itself.

## Feedback form

`feedback.js` sends the form to the app's Supabase project. It needs
`supabase/migrations/20261228000000_feedback.sql` applied first; until then the
form asks people to email instead. To read what arrives, see "Feedback" in
[supabase/README.md](../supabase/README.md).

## Images

The screens are the raw captures from the **App Store screenshots** workflow
(`app-store/raw/` on the `ci-screenshots` branch), made from sample data and
resized to 660 pixels wide. If you replace one, update its `alt` text, which
quotes its numbers. `img/share.png` is what appears when someone shares the link.

The fonts are Barlow Condensed and Inter, both under the SIL Open Font License.
