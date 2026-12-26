// Creates the Medusa admin user, unless its login already works. Run by the
// medusa-setup Job after every sync, from the Medusa image.
const { execFileSync } = require('node:child_process');

const { ADMIN_EMAIL: email, ADMIN_PASSWORD: password } = process.env;

async function canLogIn() {
  const response = await fetch('http://medusa/auth/user/emailpass', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ email, password }),
    signal: AbortSignal.timeout(30000)
  });
  if (response.ok) return true;
  if (response.status === 401) return false;
  throw new Error(`Login check failed with HTTP ${response.status}`);
}

async function main() {
  if (await canLogIn()) {
    console.log(`Admin ${email} already exists`);
    return;
  }
  try {
    execFileSync('node_modules/.bin/medusa', ['user', '-e', email, '-p', password], { stdio: 'inherit' });
  } catch {
    // The original error contains the command line, and so the password
    throw new Error(`Could not create admin ${email}. If it exists with an older password, recreate the preview.`);
  }
  if (!(await canLogIn())) throw new Error(`Admin ${email} was created but cannot log in`);
  console.log(`Admin ${email} created`);
}

main().catch((error) => {
  console.error(error.message);
  process.exit(1);
});
