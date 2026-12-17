const express = require('express');

const app = express();
const DEFAULT_PORT = 3000;

app.get('/', (req, res) => {
  res.send('Hello world');
});

app.get('/good-evening', (req, res) => {
  res.send('Good evening');
});

const port = Number(process.env.PORT) || DEFAULT_PORT;

if (require.main === module) {
  app.listen(port, () => {
    console.log(`Server listening on http://localhost:${port}`);
  });
}

module.exports = app;
