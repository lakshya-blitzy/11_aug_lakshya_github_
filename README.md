# 11_aug_lakshya_github_

A Node.js Express service that serves two greeting routes.

Requires Node.js with npm. Install the declared `express` dependency (`5.3.0` in `package.json`) and start the server:

    npm install
    node server.js

The server listens on port 3000 and serves exactly two routes:

- `GET /` returns `Hello world` as `text/html; charset=utf-8`.
- `GET /good-evening` returns `Good evening` as `text/html; charset=utf-8`.
