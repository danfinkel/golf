# Contributing to D-Plane

D-Plane is a personal project, so replies may take a while. Bug reports,
fixes and ideas are welcome.

- **Found a bug?** [Open an issue](https://github.com/danfinkel/golf/issues/new/choose).
- **Security problem?** Email it instead; see [SECURITY.md](SECURITY.md).
- **Planning something big?** Open an issue first, so you don't build
  something that won't be merged.

## Making a change

1. Build the app: see [Set up and build](README.md#set-up-and-build). You
   don't need a TrackMan account or a Supabase project; **Try with sample
   data** fills every dashboard.
2. Change `project.yml`, not the Xcode project, which is generated and never
   committed.
3. If you add or change a screen, add a step to the acceptance tests. See
   [docs/testing.md](docs/testing.md).
4. Open a pull request against `main`. Its tests have to pass before it is
   merged.

Never commit TrackMan tokens, API keys or anyone's real golf data. Use made-up
data in tests and screenshots.

By contributing, you agree that your work is released under the project's
[MIT License](LICENSE).
