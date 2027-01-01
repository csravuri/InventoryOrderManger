import { createApp } from "./app.js";
import { getConfig } from "./config.js";

const config = getConfig();
const app = createApp();

app.listen(config.PORT, () => {
  console.log(`IO Manager API listening on port ${config.PORT}`);
});
