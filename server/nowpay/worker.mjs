import { createNowPayHandler } from './lib/router.mjs';

export default {
  async fetch(request, env) {
    const handler = createNowPayHandler(env);
    return handler(request);
  },
};
