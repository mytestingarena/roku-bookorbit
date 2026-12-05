# Tests

* `npx bsc --project bsconfig.json --noEmit` compiles/lints the whole channel.
* `mock-server.js` is a tiny stand-in for the Book Orbit API (login, refresh, library query,
  progress save). The BrightScript HTTP/auth layer was exercised against it with
  [brs-engine](https://www.npmjs.com/package/brs-engine) (`npx brs-cli test.brs`), by concatenating
  `source/Util.brs`, `source/Http.brs` and `components/ApiTask.brs` with a small `Main()`.
* Nothing here has run on a real Roku; see the README "Not verified on a device" section.
