# Admin SDK example

A read-only script. It prints the 5 newest placed orders and the 5 variants with the lowest stock. It does not change anything in the store.

## Run

1. Create a secret key in **Settings → API keys**. Give it only the scopes `read_orders` and `read_stock`.
2. Install dependencies in this folder:

   ```
   npm install
   ```

3. Set the two variables and run the script:

   ```
   export CONNECT_MARKET_URL=https://your-store.example.com
   export CONNECT_MARKET_SECRET_KEY=<your secret key>
   npm start
   ```

If a variable is missing, the script exits with code 1 and says which one. The key is never printed.

Keep the key in your shell or a secret store. Do not put it in this folder or in git.
