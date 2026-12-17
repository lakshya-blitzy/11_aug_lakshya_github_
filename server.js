const express = require('express');

const app = express();
const DEFAULT_PORT = 3000;

/** Answers GET / with status 200 and the body "Hello world" as text/html; charset=utf-8. */
app.get('/', (req, res) => {
  res.send('Hello world');
});

/** Answers GET /good-evening with status 200 and the body "Good evening" as text/html; charset=utf-8. */
app.get('/good-evening', (req, res) => {
  res.send('Good evening');
});

if (require.main === module) {
  const port = Number(process.env.PORT) || DEFAULT_PORT;

  app.listen(port, (error) => {
    if (error) {
      console.error(`Failed to listen on port ${port}: ${error.code || error.message}`);
      process.exitCode = 1;
      return;
    }

    // The only startup output is the resolved listening port: environment
    // values must never be logged from this process, so nothing else is printed.
    console.log(`Server listening on http://localhost:${port}`);
  });
}

module.exports = app;
