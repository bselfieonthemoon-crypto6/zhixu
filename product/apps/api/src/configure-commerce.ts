import {assertSchemaReady,pool,tx} from '@zhixu/db';
import {installCommercialCatalog} from './commercial-catalog.js';

try {
  await assertSchemaReady();
  console.log(await tx(installCommercialCatalog));
} finally {
  await pool.end();
}
