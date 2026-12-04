import {seriesGenePresets} from './series-gene-presets';
import {additionalBriefPresets,seriesBriefPresets} from './series-brief-presets';
import {STUDIO_TOOL_IDS} from '@zhixu/contracts';
import pg from 'pg';
function dbSetting(name:string,fallback:number,min:number,max:number){const raw=process.env[name];if(raw===undefined)return fallback;if(!/^(0|[1-9][0-9]*)$/.test(raw))throw new Error(`INVALID_DB_CONFIG: ${name}`);const value=Number(raw);if(!Number.isSafeInteger(value)||value<min||value>max)throw new Error(`INVALID_DB_CONFIG: ${name}`);return value;}
const databaseSchema=process.env.DATABASE_SCHEMA;
if(databaseSchema!==undefined&&!/^[a-z][a-z0-9_]{0,62}$/.test(databaseSchema)){
 throw new Error('INVALID_DB_CONFIG: DATABASE_SCHEMA');
}
if(process.env.ZHIXU_TEST_SCHEMA_READY==='1'&&!databaseSchema?.startsWith('test_')){
 throw new Error('INVALID_DB_CONFIG: DATABASE_SCHEMA (test schema required)');
}
export const pool=new pg.Pool({
 connectionString:process.env.DATABASE_URL,
 max:dbSetting('DB_POOL_MAX',12,1,100),
 connectionTimeoutMillis:dbSetting('DB_CONNECTION_TIMEOUT_MS',5000,100,120000),
 idleTimeoutMillis:dbSetting('DB_IDLE_TIMEOUT_MS',30000,1000,600000),
 statement_timeout:dbSetting('DB_STATEMENT_TIMEOUT_MS',0,0,900000),
 lock_timeout:dbSetting('DB_LOCK_TIMEOUT_MS',0,0,900000),
 // Apply the explicit schema after libpq startup options, before any borrower can run SQL.
 onConnect:databaseSchema===undefined?undefined:async client=>{
  await client.query("SELECT pg_catalog.set_config('search_path',$1,false)",[databaseSchema]);
  const {rows:[row]}=await client.query('SELECT pg_catalog.current_schema() AS schema');
  if(row.schema!==databaseSchema)throw new Error('INVALID_DB_CONFIG: DATABASE_SCHEMA is missing or inaccessible');
 },
});
// pg removes failed idle connections before emitting this event.
const reportConnectionLoss=()=>console.error(JSON.stringify({event:'database_connection_lost'}));
pool.on('error',reportConnectionLoss);
pool.on('acquire',client=>client.on('error',reportConnectionLoss));
pool.on('release',(_error,client)=>client.off('error',reportConnectionLoss));

export type DB=pg.PoolClient;
export async function tx<T>(fn:(c:DB)=>Promise<T>, connection?:DB):Promise<T>{
 const c=connection??await pool.connect();
 let discard=false;
 try{
  await c.query('BEGIN');
  const result=await fn(c);
  await c.query('COMMIT');
  return result;
 }catch(error){
  try{await c.query('ROLLBACK');}catch{discard=true;}
  throw error;
 }finally{
  if(!connection)c.release(discard);
 }
}
const BASE_SCHEMA_VERSION='20261102-payment-recovery-auth-gates-1';
const AFFILIATE_SCHEMA_VERSION='20261121-affiliates-1';
const AFFILIATE_CASH_SCHEMA_VERSION='20261122-affiliate-cash-pending-2';
const PROVIDER_HEALTH_VERSION='20261122-provider-channel-health-1';
const GENERATED_OUTPUTS_SCHEMA_VERSION='20261122-generated-outputs-1';
const WORKSPACE_SCHEMA_VERSION='20261122-workspace-1';
const COLLECTIONS_SCHEMA_VERSION='20261122-collections-1';
const GALLERY_METADATA_SCHEMA_VERSION='20261122-gallery-metadata-1';
const COLLECTION_DETAILS_SCHEMA_VERSION='20261122-collection-details-1';
const GALLERY_PURGE_SCHEMA_VERSION='20261123-gallery-purge-account-tools-1';
const PROMOTION_SCHEMA_VERSION='20261123-promotion-acquisition-1';
const TOOL_VISIBILITY_SCHEMA_VERSION='20261123-tool-visibility-1';
const CUSTOMER_SUPPORT_VERSION='20261123-customer-support-1';
const PACKAGE_PRICING_VERSION='20261123-package-pricing-2';
const STUDIO_TOOLS_VERSION='20261124-studio-tools-1';
const PROMPT_LIBRARY_VERSION='20261124-studio-prompt-library-1';
const MATERIAL_CATEGORIES_VERSION='20261125-material-categories-1';
const SINGLE_DESIGN_VERSION='20261125-single-design-1';
const DESIGN_RESOURCES_VERSION='20261125-design-resources-1';
const BRIEF_PRESETS_VERSION='20261125-brief-presets-1';
const INSPIRATION_VERSION='20261125-inspiration-genes-1';
const ADDITIONAL_BRIEFS_VERSION='20261125-brief-presets-2';
const BRIEF_NAMES_VERSION='20261125-brief-preset-names-1';
const GENE_LOCKS_VERSION='20261125-account-gene-locks-1';
const GENE_NAMES_VERSION='20261125-gene-preset-names-1';
const USER_PHONE_VERSION='20261125-user-phone-1';
const PHONE_CODES_VERSION='20261125-phone-codes-1';
const SUPPORT_CONTEXT_VERSION='20261125-support-context-1';
const PHONE_RESET_VERSION='20261125-phone-reset-1';
const REFUND_NOTIFICATIONS_VERSION='20261125-refund-notifications-1';
const STYLE_REVIEWS_VERSION='20261126-style-reviews-1';
const ACCOUNT_MANAGEMENT_VERSION='20261127-account-management-1';
const DIRECT_DOWNLINES_VERSION='20261127-direct-downlines-1';
const USER_NUMBERS_VERSION='20261127-user-numbers-1';
const IMAGE_RECEIPTS_VERSION='20261127-br-image-receipts-1';
const PRODUCTION_SMS_VERSION='20261203-production-sms-1';
const AUDIT_READ_VERSION='20261203-admin-audit-read-1';
const AFFILIATE_SETTLEMENT_VERSION='20261203-affiliate-settlements-1';
const TEMPORARY_RECORD_RETENTION_VERSION='20261203-temporary-record-retention-1';
const DURABLE_QUEUE_VERSION='20261204-durable-generation-queue-1';
export const SCHEMA_VERSION=DURABLE_QUEUE_VERSION;
export async function assertSchemaReady(){try{const row=(await pool.query('SELECT version FROM schema_migrations WHERE version=$1',[SCHEMA_VERSION])).rows[0];if(!row)throw new Error('missing');}catch{throw new Error('Database schema is not ready; run npm run migrate -w @zhixu/api before starting production API');}}
export async function migrate(){if(process.env.ZHIXU_TEST_SCHEMA_READY==='1'&&databaseSchema?.startsWith('test_'))return;await tx(async c=>{await c.query('SELECT pg_advisory_xact_lock(418017)');await c.query('CREATE TABLE IF NOT EXISTS schema_migrations(version text PRIMARY KEY,applied_at timestamptz NOT NULL DEFAULT now())');if((await c.query('SELECT version FROM schema_migrations WHERE version=$1',[BASE_SCHEMA_VERSION])).rowCount)return;await c.query(`
CREATE TABLE IF NOT EXISTS users(id uuid PRIMARY KEY,email text UNIQUE NOT NULL,name text NOT NULL DEFAULT '',password_hash text NOT NULL,status text NOT NULL DEFAULT 'active',created_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE IF NOT EXISTS auth_rate_buckets(scope text NOT NULL CHECK(scope IN ('account','ip','pair')),bucket integer NOT NULL CHECK(bucket>=0 AND bucket<16777216),window_started timestamptz NOT NULL,attempts integer NOT NULL CHECK(attempts>=0),PRIMARY KEY(scope,bucket));
CREATE INDEX IF NOT EXISTS auth_rate_buckets_expiry_idx ON auth_rate_buckets(window_started);
ALTER TABLE users ADD COLUMN IF NOT EXISTS email_verified_at timestamptz;
CREATE TABLE IF NOT EXISTS account_mail_configs(id uuid PRIMARY KEY,config jsonb NOT NULL,secret_cipher text NOT NULL,created_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE IF NOT EXISTS account_mail_tokens(id uuid PRIMARY KEY,user_id uuid NOT NULL REFERENCES users(id),purpose text NOT NULL CHECK(purpose IN ('verify','reset')),token_hash text UNIQUE NOT NULL,password_digest text NOT NULL,expires_at timestamptz NOT NULL,used_at timestamptz,created_at timestamptz NOT NULL DEFAULT now());
CREATE INDEX IF NOT EXISTS account_mail_tokens_user_created ON account_mail_tokens(user_id,purpose,created_at DESC);
CREATE INDEX IF NOT EXISTS users_admin_search_email ON users(lower(email));
CREATE TABLE IF NOT EXISTS admins(id uuid PRIMARY KEY,email text UNIQUE NOT NULL,password_hash text NOT NULL,mfa_cipher text NOT NULL,permissions jsonb NOT NULL,status text NOT NULL DEFAULT 'active',last_totp bigint NOT NULL DEFAULT -1,created_at timestamptz DEFAULT now());
ALTER TABLE admins ADD COLUMN IF NOT EXISTS recovery_hashes jsonb NOT NULL DEFAULT '[]'::jsonb;
CREATE TABLE IF NOT EXISTS mfa_enrollments(id uuid PRIMARY KEY,admin_id uuid NOT NULL,secret_cipher text NOT NULL,expires_at timestamptz NOT NULL,consumed boolean NOT NULL DEFAULT false);
CREATE TABLE IF NOT EXISTS sessions(id uuid PRIMARY KEY,subject_type text NOT NULL,subject_id uuid NOT NULL,access_hash text UNIQUE NOT NULL,refresh_hash text UNIQUE NOT NULL,family_id uuid NOT NULL,csrf_hash text,expires_at timestamptz NOT NULL,refresh_expires_at timestamptz NOT NULL,revoked_at timestamptz,mfa_at timestamptz,created_at timestamptz DEFAULT now());
ALTER TABLE sessions ADD COLUMN IF NOT EXISTS device_label text NOT NULL DEFAULT '';
-- Prior local test-admin sessions falsely recorded MFA; require fresh admin login.
UPDATE sessions SET revoked_at=now() WHERE subject_type='admin' AND revoked_at IS NULL AND NOT EXISTS(SELECT 1 FROM schema_migrations WHERE version='20261102-payment-recovery-auth-gates-1');
CREATE TABLE IF NOT EXISTS challenges(id uuid PRIMARY KEY,admin_id uuid NOT NULL,expires_at timestamptz NOT NULL,used boolean DEFAULT false);
CREATE TABLE IF NOT EXISTS wallets(user_id uuid PRIMARY KEY REFERENCES users(id),available_units bigint NOT NULL DEFAULT 0 CHECK(available_units>=0),reserved_units bigint NOT NULL DEFAULT 0 CHECK(reserved_units>=0),revision bigint NOT NULL DEFAULT 0);
CREATE TABLE IF NOT EXISTS ledger(id uuid PRIMARY KEY,user_id uuid NOT NULL,delta_available bigint NOT NULL,delta_reserved bigint NOT NULL,kind text NOT NULL,business_key text UNIQUE NOT NULL,actor_id uuid,reason text NOT NULL,job_id uuid,order_id uuid,created_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE IF NOT EXISTS prices(id uuid PRIMARY KEY,status text NOT NULL,rules jsonb NOT NULL,created_at timestamptz DEFAULT now(),published_at timestamptz);
CREATE TABLE IF NOT EXISTS providers(id uuid PRIMARY KEY,provider_id uuid NOT NULL,version integer NOT NULL,config jsonb NOT NULL,secret_cipher text NOT NULL,key_mask text NOT NULL,status text NOT NULL,created_at timestamptz DEFAULT now());
CREATE TABLE IF NOT EXISTS packages(id uuid PRIMARY KEY,name text NOT NULL,description text NOT NULL,amount_fen bigint NOT NULL CHECK(amount_fen>0),credit_units bigint NOT NULL CHECK(credit_units>0),status text NOT NULL,created_at timestamptz DEFAULT now());
CREATE TABLE IF NOT EXISTS active_provider(singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),provider_version_id uuid NOT NULL REFERENCES providers(id),changed_at timestamptz NOT NULL DEFAULT now());
INSERT INTO active_provider(singleton,provider_version_id) SELECT true,id FROM providers WHERE status='published' ORDER BY created_at DESC LIMIT 1 ON CONFLICT(singleton) DO NOTHING;
CREATE TABLE IF NOT EXISTS quotes(id uuid PRIMARY KEY,user_id uuid NOT NULL,spec_digest text NOT NULL,price_id uuid NOT NULL,provider_id uuid NOT NULL,plan jsonb NOT NULL,items jsonb NOT NULL,maximum_units bigint NOT NULL,expires_at timestamptz NOT NULL,consumed_job_id uuid UNIQUE);
CREATE TABLE IF NOT EXISTS jobs(id uuid PRIMARY KEY,user_id uuid NOT NULL,work_instance_id uuid NOT NULL,tool_id text NOT NULL,operation text NOT NULL,quote_id uuid UNIQUE NOT NULL,status text NOT NULL,revision bigint NOT NULL DEFAULT 0,upload_hash text NOT NULL,lease_owner uuid,lease_until timestamptz,created_at timestamptz DEFAULT now());
ALTER TABLE jobs ADD COLUMN IF NOT EXISTS safe_error_code text;
ALTER TABLE jobs ADD COLUMN IF NOT EXISTS safe_error_stage text;
ALTER TABLE jobs ADD COLUMN IF NOT EXISTS cancel_requested boolean NOT NULL DEFAULT false;
ALTER TABLE jobs ADD COLUMN IF NOT EXISTS execution_node uuid;
ALTER TABLE jobs ADD COLUMN IF NOT EXISTS queued_at timestamptz;
CREATE TABLE IF NOT EXISTS execution_fairness(user_id uuid PRIMARY KEY,last_started timestamptz NOT NULL);
CREATE TABLE IF NOT EXISTS executor_nodes(id uuid PRIMARY KEY,expires_at timestamptz NOT NULL,draining boolean NOT NULL DEFAULT false);
ALTER TABLE executor_nodes ADD COLUMN IF NOT EXISTS endpoint text;
CREATE TABLE IF NOT EXISTS runtime_settings(key text PRIMARY KEY,config jsonb NOT NULL,updated_at timestamptz NOT NULL DEFAULT now());
CREATE INDEX IF NOT EXISTS jobs_dispatch_queue ON jobs(execution_node,queued_at,id) WHERE status='queued';
CREATE TABLE IF NOT EXISTS job_items(id uuid PRIMARY KEY,job_id uuid NOT NULL REFERENCES jobs(id),item_key text NOT NULL,label text NOT NULL,kind text NOT NULL,quoted_units bigint NOT NULL,settled_units bigint NOT NULL DEFAULT 0,released_units bigint NOT NULL DEFAULT 0,state text NOT NULL DEFAULT 'pending',output_digest text,output_bytes integer,output_mime text,output_expires timestamptz,nonce_hash text,transfer_complete boolean NOT NULL DEFAULT false,hold_deadline timestamptz DEFAULT now()+interval '24 hours',safe_error text,CHECK(settled_units+released_units<=quoted_units));
ALTER TABLE job_items ADD COLUMN IF NOT EXISTS metadata jsonb;
ALTER TABLE job_items ADD COLUMN IF NOT EXISTS delivery_started_at timestamptz;
ALTER TABLE job_items ADD COLUMN IF NOT EXISTS delivery_completed_at timestamptz;
ALTER TABLE job_items ADD COLUMN IF NOT EXISTS acknowledged_at timestamptz;
ALTER TABLE job_items ADD COLUMN IF NOT EXISTS settlement_basis text;
ALTER TABLE job_items ADD COLUMN IF NOT EXISTS resolution_reason text;
ALTER TABLE job_items ADD COLUMN IF NOT EXISTS review_required_at timestamptz;
ALTER TABLE job_items ADD COLUMN IF NOT EXISTS delivery_evidence_version text;
UPDATE job_items SET delivery_evidence_version='legacy-complete' WHERE delivery_evidence_version IS NULL AND transfer_complete=true;
UPDATE job_items SET delivery_evidence_version='legacy-unknown',state='delivery_review',review_required_at=coalesce(review_required_at,now()) WHERE delivery_evidence_version IS NULL AND output_digest IS NOT NULL AND state NOT IN ('settled','released');
UPDATE job_items SET delivery_evidence_version='legacy-final' WHERE delivery_evidence_version IS NULL AND state IN ('settled','released');
UPDATE job_items SET delivery_evidence_version='transport-v2' WHERE delivery_evidence_version IS NULL;
UPDATE jobs SET status='reconciliation_required' WHERE id IN (SELECT job_id FROM job_items WHERE state='delivery_review');
ALTER TABLE job_items ALTER COLUMN delivery_evidence_version SET DEFAULT 'transport-v2';
ALTER TABLE quotes ADD COLUMN IF NOT EXISTS delivery_policy_version text NOT NULL DEFAULT 'legacy-receipt-v1';
ALTER TABLE quotes ALTER COLUMN delivery_policy_version SET DEFAULT 'delivery-evidence-v2';
ALTER TABLE job_items ALTER COLUMN hold_deadline SET DEFAULT now()+interval '24 hours';
UPDATE job_items SET hold_deadline=(SELECT created_at+interval '24 hours' FROM jobs WHERE jobs.id=job_items.job_id) WHERE hold_deadline IS NULL;
CREATE TABLE IF NOT EXISTS attempts(id uuid PRIMARY KEY,job_id uuid NOT NULL,item_id uuid NOT NULL,status text NOT NULL,dispatch_at timestamptz DEFAULT now());
ALTER TABLE attempts ADD COLUMN IF NOT EXISTS estimated_cost_fen bigint NOT NULL DEFAULT 0;
CREATE TABLE IF NOT EXISTS async_image_operations(
 id uuid PRIMARY KEY REFERENCES attempts(id),job_id uuid NOT NULL REFERENCES jobs(id),item_id uuid NOT NULL REFERENCES job_items(id),provider_id uuid NOT NULL REFERENCES providers(id),
 client_business_id text UNIQUE NOT NULL,remote_id text,status text NOT NULL DEFAULT 'submitting',progress integer,
 recovery_mode text NOT NULL CHECK(recovery_mode IN ('passthrough','requires_inputs')),output_url_cipher text,
 submitted_at timestamptz NOT NULL DEFAULT now(),deadline_at timestamptz NOT NULL,next_poll_at timestamptz NOT NULL DEFAULT now(),poll_errors integer NOT NULL DEFAULT 0,
 CHECK(progress IS NULL OR progress BETWEEN 0 AND 100));
CREATE INDEX IF NOT EXISTS async_image_operations_poll ON async_image_operations(next_poll_at) WHERE status NOT IN ('failed','expired','cancelled','consumed');
CREATE TABLE IF NOT EXISTS provider_probe_attempts(id uuid PRIMARY KEY,provider_id uuid NOT NULL,actor_id uuid NOT NULL,call_count integer NOT NULL,estimated_cost_fen bigint NOT NULL,status text NOT NULL,created_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE IF NOT EXISTS idempotency(actor text NOT NULL,operation text NOT NULL,key text NOT NULL,digest text NOT NULL,resource_id uuid NOT NULL,PRIMARY KEY(actor,operation,key));
CREATE TABLE IF NOT EXISTS orders(id uuid PRIMARY KEY,user_id uuid NOT NULL,package_id uuid NOT NULL,amount_fen bigint NOT NULL,credit_units bigint NOT NULL,status text NOT NULL DEFAULT 'pending',channel text NOT NULL,created_at timestamptz DEFAULT now());
CREATE TABLE IF NOT EXISTS recharge_rules(id uuid PRIMARY KEY,status text NOT NULL,min_amount_fen bigint NOT NULL CHECK(min_amount_fen>0),max_amount_fen bigint NOT NULL CHECK(max_amount_fen>=min_amount_fen),credit_units_per_yuan bigint NOT NULL CHECK(credit_units_per_yuan>0),step_fen bigint NOT NULL DEFAULT 100 CHECK(step_fen=100),created_at timestamptz NOT NULL DEFAULT now(),published_at timestamptz);
ALTER TABLE orders ALTER COLUMN package_id DROP NOT NULL;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS topup_rule_id uuid REFERENCES recharge_rules(id);
CREATE TABLE IF NOT EXISTS merchant_configs(id uuid PRIMARY KEY,channel text NOT NULL,app_id text NOT NULL,merchant_id text NOT NULL,notify_url text NOT NULL,enabled boolean NOT NULL,secret_cipher text NOT NULL,created_at timestamptz DEFAULT now());
ALTER TABLE orders ADD COLUMN IF NOT EXISTS expires_at timestamptz NOT NULL DEFAULT now()+interval '15 minutes';
ALTER TABLE orders ADD COLUMN IF NOT EXISTS merchant_config_id uuid;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS checkout_url text;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS checkout_started boolean NOT NULL DEFAULT false;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS checkout_state text NOT NULL DEFAULT 'unconfigured';
UPDATE orders SET checkout_state=CASE WHEN checkout_url IS NOT NULL THEN 'ready' WHEN checkout_started THEN 'uncertain' ELSE 'unconfigured' END WHERE checkout_state='unconfigured';
ALTER TABLE orders ADD COLUMN IF NOT EXISTS payment_next_query_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE orders ADD COLUMN IF NOT EXISTS payment_query_attempts integer NOT NULL DEFAULT 0;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS payment_query_lease_until timestamptz;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS payment_query_token uuid;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS payment_last_checked_at timestamptz;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS payment_last_error_code text;
CREATE INDEX IF NOT EXISTS orders_payment_recovery ON orders(payment_next_query_at) WHERE checkout_started=true AND status IN ('pending','expired','reconciliation_required');
ALTER TABLE orders ADD COLUMN IF NOT EXISTS channel_transaction_id text;
CREATE UNIQUE INDEX IF NOT EXISTS orders_channel_transaction ON orders(channel,channel_transaction_id) WHERE channel_transaction_id IS NOT NULL;
CREATE TABLE IF NOT EXISTS refunds(id uuid PRIMARY KEY,order_id uuid NOT NULL,state text NOT NULL,amount_fen bigint NOT NULL,credit_units bigint NOT NULL,reason text NOT NULL,created_at timestamptz NOT NULL);
CREATE TABLE IF NOT EXISTS payment_reconciliations(id uuid PRIMARY KEY,channel text NOT NULL,event_id text NOT NULL,order_id uuid NOT NULL,transaction_id text NOT NULL,amount_fen bigint NOT NULL,currency text NOT NULL,merchant_config_id uuid NOT NULL,state text NOT NULL,reason text NOT NULL,body_digest text NOT NULL,created_at timestamptz NOT NULL DEFAULT now(),UNIQUE(channel,event_id));
CREATE TABLE IF NOT EXISTS payment_events(channel text NOT NULL,event_id text NOT NULL,body_digest text NOT NULL,order_id uuid NOT NULL,verified_at timestamptz NOT NULL,PRIMARY KEY(channel,event_id));
CREATE TABLE IF NOT EXISTS audit(id uuid PRIMARY KEY,actor_id uuid,permission text NOT NULL,resource_id text,action text NOT NULL,reason text NOT NULL,created_at timestamptz DEFAULT now());
CREATE INDEX IF NOT EXISTS jobs_user_status ON jobs(user_id,status);
CREATE INDEX IF NOT EXISTS jobs_status_lease ON jobs(status,lease_until);
CREATE INDEX IF NOT EXISTS job_items_job_id ON job_items(job_id,id);
CREATE INDEX IF NOT EXISTS job_items_open_hold ON job_items(hold_deadline) WHERE state NOT IN ('settled','released');
CREATE INDEX IF NOT EXISTS attempts_job ON attempts(job_id);
CREATE INDEX IF NOT EXISTS attempts_item ON attempts(item_id);
CREATE INDEX IF NOT EXISTS attempts_dispatch_cost ON attempts(dispatch_at) WHERE estimated_cost_fen>0;
CREATE INDEX IF NOT EXISTS provider_probe_created ON provider_probe_attempts(created_at);
CREATE INDEX IF NOT EXISTS provider_probe_actor_created ON provider_probe_attempts(actor_id,created_at);
CREATE INDEX IF NOT EXISTS sessions_subject_created ON sessions(subject_type,subject_id,created_at DESC) WHERE revoked_at IS NULL;
CREATE INDEX IF NOT EXISTS sessions_family ON sessions(family_id);
CREATE INDEX IF NOT EXISTS orders_pending_expiry ON orders(expires_at) WHERE status='pending';
CREATE INDEX IF NOT EXISTS ledger_user_created ON ledger(user_id,created_at DESC);
CREATE INDEX IF NOT EXISTS jobs_user_created ON jobs(user_id,created_at DESC,id DESC);
CREATE INDEX IF NOT EXISTS jobs_user_live_lease ON jobs(user_id,lease_until) WHERE lease_owner IS NOT NULL;
CREATE INDEX IF NOT EXISTS jobs_live_leases ON jobs(lease_until) WHERE lease_owner IS NOT NULL;
CREATE INDEX IF NOT EXISTS audit_mfa_failures ON audit(actor_id,created_at DESC) WHERE action='mfa-failed';
CREATE OR REPLACE FUNCTION immutable_record() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'append only'; END $$;
DROP TRIGGER IF EXISTS ledger_immutable ON ledger; CREATE TRIGGER ledger_immutable BEFORE UPDATE OR DELETE ON ledger FOR EACH ROW EXECUTE FUNCTION immutable_record();
DROP TRIGGER IF EXISTS audit_immutable ON audit; CREATE TRIGGER audit_immutable BEFORE UPDATE OR DELETE ON audit FOR EACH ROW EXECUTE FUNCTION immutable_record();
`);await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[BASE_SCHEMA_VERSION]);});await migrateAffiliates();await migrateAffiliateCashPending();await migrateProviderHealth();await migrateGeneratedOutputs();await migrateWorkspace();await migrateCollections();await migrateGalleryMetadata();await migrateCollectionDetails();await migrateGalleryPurgeAndFavoriteTools();await migratePromotion();await migrateToolVisibility();await migrateCustomerSupport();await migratePackagePricing();await migrateStudioTools();await migratePromptLibrary();await migrateMaterialCategories();await migrateSingleDesign();await migrateDesignResources();await migrateBriefPresets();await migrateInspiration();await migrateAdditionalBriefs();await migrateBriefNames();await migrateGeneLocks();await migrateGenePresetNames();await migrateUserPhones();await migratePhoneCodes();await migrateSupportContext();await migratePhoneResets();await migrateRefundNotifications();await migrateStyleReviews();await migrateAccountManagement();await migrateDirectDownlines();await migrateUserNumbers();await migrateImageReceipts();await migrateProductionSms();await migrateJobsCreatedIndex();await migrateAuditRead();await migrateAffiliateSettlements();await migrateTemporaryRecordRetention();await migrateDurableQueue();}

async function migrateAffiliates(){await tx(async c=>{await c.query('SELECT pg_advisory_xact_lock(418017)');if((await c.query('SELECT version FROM schema_migrations WHERE version=$1',[AFFILIATE_SCHEMA_VERSION])).rowCount)return;await c.query(`
CREATE TABLE IF NOT EXISTS affiliate_agents(id uuid PRIMARY KEY,user_id uuid NOT NULL UNIQUE REFERENCES users(id),code text NOT NULL UNIQUE CHECK(code=upper(code)),rate_bps integer CHECK(rate_bps BETWEEN 0 AND 10000),created_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE IF NOT EXISTS affiliate_settings(singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),default_rate_bps integer NOT NULL DEFAULT 0 CHECK(default_rate_bps BETWEEN 0 AND 10000));
INSERT INTO affiliate_settings VALUES(true,0) ON CONFLICT(singleton) DO NOTHING;
CREATE TABLE IF NOT EXISTS affiliate_referrals(user_id uuid PRIMARY KEY REFERENCES users(id),agent_id uuid NOT NULL REFERENCES affiliate_agents(id),created_at timestamptz NOT NULL DEFAULT now());
ALTER TABLE orders ADD COLUMN IF NOT EXISTS affiliate_agent_id uuid REFERENCES affiliate_agents(id),ADD COLUMN IF NOT EXISTS affiliate_rate_bps integer CHECK(affiliate_rate_bps BETWEEN 0 AND 10000),ADD COLUMN IF NOT EXISTS paid_amount_fen bigint CHECK(paid_amount_fen>=0 AND paid_amount_fen<=amount_fen);
ALTER TABLE payment_reconciliations ADD COLUMN IF NOT EXISTS cash_explicit boolean NOT NULL DEFAULT false, ADD COLUMN IF NOT EXISTS paid_amount_fen bigint CHECK(paid_amount_fen>=0 AND paid_amount_fen<=amount_fen);
CREATE TABLE IF NOT EXISTS affiliate_entries(id uuid PRIMARY KEY,agent_id uuid NOT NULL REFERENCES affiliate_agents(id),kind text NOT NULL CHECK(kind IN ('earn','refund','payout')),delta_fen bigint NOT NULL,order_id uuid REFERENCES orders(id),refund_id uuid REFERENCES refunds(id),payout_reference text UNIQUE,created_by uuid,note text NOT NULL DEFAULT '',created_at timestamptz NOT NULL DEFAULT now(),CHECK((kind='earn' AND delta_fen>=0 AND order_id IS NOT NULL AND refund_id IS NULL AND payout_reference IS NULL) OR (kind='refund' AND delta_fen<=0 AND order_id IS NOT NULL AND refund_id IS NOT NULL AND payout_reference IS NULL) OR (kind='payout' AND delta_fen<0 AND order_id IS NULL AND refund_id IS NULL AND payout_reference IS NOT NULL)));
CREATE UNIQUE INDEX IF NOT EXISTS affiliate_order_event ON affiliate_entries(order_id,kind) WHERE kind IN ('earn','refund');
CREATE UNIQUE INDEX IF NOT EXISTS affiliate_refund_event ON affiliate_entries(refund_id) WHERE refund_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS affiliate_entries_agent ON affiliate_entries(agent_id,created_at);
CREATE OR REPLACE FUNCTION reject_affiliate_entry_mutation() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'Affiliate ledger is immutable'; END $$;
DROP TRIGGER IF EXISTS affiliate_entries_immutable ON affiliate_entries;
CREATE TRIGGER affiliate_entries_immutable BEFORE UPDATE OR DELETE ON affiliate_entries FOR EACH ROW EXECUTE FUNCTION reject_affiliate_entry_mutation();
`);await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[AFFILIATE_SCHEMA_VERSION]);});}

async function migrateAffiliateCashPending(){
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if((await c.query('SELECT version FROM schema_migrations WHERE version=$1',[AFFILIATE_CASH_SCHEMA_VERSION])).rowCount)return;
  await c.query(`
   ALTER TABLE orders ADD COLUMN IF NOT EXISTS affiliate_cash_pending boolean NOT NULL DEFAULT false,
    ADD COLUMN IF NOT EXISTS payment_cash_uncertain boolean NOT NULL DEFAULT false,
    ADD COLUMN IF NOT EXISTS payment_cash_explicit boolean NOT NULL DEFAULT false;
   DO $$ BEGIN
    IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='orders'::regclass AND conname='affiliate_snapshot_pair') THEN
     ALTER TABLE orders ADD CONSTRAINT affiliate_snapshot_pair CHECK((affiliate_agent_id IS NULL)=(affiliate_rate_bps IS NULL));
    END IF;
    IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='orders'::regclass AND conname='affiliate_cash_pending_valid') THEN
     ALTER TABLE orders ADD CONSTRAINT affiliate_cash_pending_valid CHECK(NOT affiliate_cash_pending OR (affiliate_agent_id IS NOT NULL AND paid_amount_fen IS NULL));
    END IF;
   END $$;
   CREATE INDEX IF NOT EXISTS affiliate_referrals_agent ON affiliate_referrals(agent_id,created_at);
   CREATE INDEX IF NOT EXISTS affiliate_orders_agent ON orders(affiliate_agent_id,created_at) WHERE affiliate_agent_id IS NOT NULL;
   CREATE INDEX IF NOT EXISTS orders_affiliate_cash_recovery ON orders(payment_next_query_at,id) WHERE status='paid' AND affiliate_cash_pending;
   CREATE INDEX IF NOT EXISTS affiliate_entries_order ON affiliate_entries(order_id) WHERE order_id IS NOT NULL;
  `);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[AFFILIATE_CASH_SCHEMA_VERSION]);
 });
}

async function migrateProviderHealth(){
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if((await c.query('SELECT version FROM schema_migrations WHERE version=$1',[PROVIDER_HEALTH_VERSION])).rowCount)return;
  await c.query(`CREATE TABLE IF NOT EXISTS provider_channel_health(
   provider_version_id uuid NOT NULL REFERENCES providers(id) ON DELETE CASCADE,
   role text NOT NULL CHECK(role IN ('image','vision')),
   retry_at timestamptz NOT NULL, last_error text NOT NULL, failed_at timestamptz NOT NULL DEFAULT now(),
   probe_id uuid, probe_until timestamptz, PRIMARY KEY(provider_version_id,role),
   CHECK((probe_id IS NULL)=(probe_until IS NULL)))`);
  // Earlier tasks may already have reached a supplier even without a remote ID.
  // The initial default fences those rows. New, unsubmitted intents start NULL.
  await c.query(`ALTER TABLE async_image_operations ADD COLUMN IF NOT EXISTS submit_started_at timestamptz DEFAULT now();
   ALTER TABLE async_image_operations ALTER COLUMN submit_started_at DROP DEFAULT`);
  await c.query(`CREATE TABLE IF NOT EXISTS provider_channel_pauses(
   provider_version_id uuid NOT NULL REFERENCES providers(id) ON DELETE CASCADE,
   role text NOT NULL CHECK(role IN ('image','vision')), PRIMARY KEY(provider_version_id,role))`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[PROVIDER_HEALTH_VERSION]);
 });
}

async function migrateGeneratedOutputs(){
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if((await c.query('SELECT version FROM schema_migrations WHERE version=$1',[GENERATED_OUTPUTS_SCHEMA_VERSION])).rowCount)return;
  await c.query(`CREATE TABLE IF NOT EXISTS generated_outputs(
   item_id uuid PRIMARY KEY REFERENCES job_items(id) ON DELETE CASCADE,
   user_id uuid NOT NULL REFERENCES users(id),
   created_at timestamptz NOT NULL DEFAULT now(),
   content bytea NOT NULL CHECK(octet_length(content)>0),
   nonce text, favorite boolean NOT NULL DEFAULT false,
   style_name text CHECK(char_length(style_name) BETWEEN 1 AND 100)
  );
  ALTER TABLE generated_outputs ALTER COLUMN content SET STORAGE EXTERNAL;
  CREATE INDEX IF NOT EXISTS generated_outputs_owner_page ON generated_outputs(user_id,created_at DESC,item_id DESC);`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[GENERATED_OUTPUTS_SCHEMA_VERSION]);
 });
}

async function migrateWorkspace(){
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if((await c.query('SELECT version FROM schema_migrations WHERE version=$1',[WORKSPACE_SCHEMA_VERSION])).rowCount)return;
  await c.query(`CREATE TABLE IF NOT EXISTS user_workspaces (
   user_id uuid PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
   revision integer NOT NULL DEFAULT 0, draft jsonb);
   CREATE TABLE IF NOT EXISTS workspace_files (
    user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE, digest text NOT NULL,
    mime text NOT NULL, content bytea NOT NULL, stored_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY(user_id,digest));
   ALTER TABLE workspace_files ALTER COLUMN content SET STORAGE EXTERNAL`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[WORKSPACE_SCHEMA_VERSION]);
 });
}

async function migrateCollections(){
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[COLLECTIONS_SCHEMA_VERSION])).rowCount)return;
  await c.query(`ALTER TABLE generated_outputs ADD COLUMN IF NOT EXISTS preview bytea;
  CREATE TABLE IF NOT EXISTS asset_collections(
   id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
   kind text NOT NULL CHECK(kind IN ('style','material')), name text NOT NULL,
   details jsonb NOT NULL DEFAULT '{}',created_at timestamptz NOT NULL DEFAULT now(),
   UNIQUE(user_id,kind,name),UNIQUE(id,user_id));
  CREATE TABLE IF NOT EXISTS collection_files(
   user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,digest text NOT NULL,
   mime text NOT NULL,content bytea NOT NULL,PRIMARY KEY(user_id,digest));
  ALTER TABLE collection_files ADD COLUMN IF NOT EXISTS preview bytea;
  ALTER TABLE collection_files ALTER COLUMN content SET STORAGE EXTERNAL;
  CREATE TABLE IF NOT EXISTS asset_members(
   id uuid PRIMARY KEY,collection_id uuid NOT NULL,user_id uuid NOT NULL,name text NOT NULL,
   role text NOT NULL DEFAULT '',item_id uuid REFERENCES generated_outputs(item_id) ON DELETE CASCADE,
   file_digest text,created_at timestamptz NOT NULL DEFAULT now(),
   CHECK((item_id IS NULL)<>(file_digest IS NULL)),
   FOREIGN KEY(collection_id,user_id) REFERENCES asset_collections(id,user_id) ON DELETE CASCADE,
   FOREIGN KEY(user_id,file_digest) REFERENCES collection_files(user_id,digest),
   UNIQUE(collection_id,item_id),UNIQUE(collection_id,file_digest));
  CREATE INDEX IF NOT EXISTS collections_owner_page ON asset_collections(user_id,kind,created_at DESC,id DESC);
  CREATE INDEX IF NOT EXISTS asset_members_page ON asset_members(collection_id,created_at DESC,id DESC);
  CREATE INDEX IF NOT EXISTS asset_members_files ON asset_members(user_id,file_digest) WHERE file_digest IS NOT NULL;
  INSERT INTO asset_collections(id,user_id,kind,name)
   SELECT gen_random_uuid(),s.user_id,'style',s.style_name FROM (SELECT DISTINCT user_id,style_name FROM generated_outputs WHERE style_name IS NOT NULL)s
   ON CONFLICT(user_id,kind,name) DO NOTHING;
  INSERT INTO asset_members(id,collection_id,user_id,name,item_id)
   SELECT gen_random_uuid(),c.id,g.user_id,i.label,i.id FROM generated_outputs g JOIN job_items i ON i.id=g.item_id
   JOIN asset_collections c ON c.user_id=g.user_id AND c.kind='style' AND c.name=g.style_name
   ON CONFLICT(collection_id,item_id) DO NOTHING;`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[COLLECTIONS_SCHEMA_VERSION]);
 });
}

async function migrateGalleryMetadata(){
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[GALLERY_METADATA_SCHEMA_VERSION])).rowCount)return;
  await c.query(`ALTER TABLE generated_outputs
    ADD COLUMN IF NOT EXISTS display_name text,
    ADD COLUMN IF NOT EXISTS tags text[] NOT NULL DEFAULT '{}',
    ADD COLUMN IF NOT EXISTS pick_status text NOT NULL DEFAULT 'pending' CHECK(pick_status IN ('pending','selected','revise')),
    ADD COLUMN IF NOT EXISTS trashed boolean NOT NULL DEFAULT false`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[GALLERY_METADATA_SCHEMA_VERSION]);
 });
}

async function migrateCollectionDetails(){
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[COLLECTION_DETAILS_SCHEMA_VERSION])).rowCount)return;
  await c.query(`ALTER TABLE asset_members ADD COLUMN IF NOT EXISTS details jsonb NOT NULL DEFAULT '{}';
   ALTER TABLE asset_collections ADD COLUMN IF NOT EXISTS cover_member_id uuid REFERENCES asset_members(id) ON DELETE SET NULL`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[COLLECTION_DETAILS_SCHEMA_VERSION]);
 });
}

async function migrateGalleryPurgeAndFavoriteTools(){
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[GALLERY_PURGE_SCHEMA_VERSION])).rowCount)return;
  await c.query(`ALTER TABLE job_items ADD COLUMN IF NOT EXISTS gallery_purged_at timestamptz;
   CREATE TABLE IF NOT EXISTS user_favorite_tools(
    user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    tool_id text NOT NULL, added_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY(user_id,tool_id));
   CREATE OR REPLACE VIEW visible_asset_members AS
    SELECT m.* FROM asset_members m WHERE NOT EXISTS(
     SELECT 1 FROM generated_outputs g WHERE g.item_id=m.item_id AND g.trashed)`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[GALLERY_PURGE_SCHEMA_VERSION]);
 });
}

async function migratePromotion() {
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if ((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[PROMOTION_SCHEMA_VERSION])).rowCount) return;
  await c.query(`
    ALTER TABLE users ADD COLUMN IF NOT EXISTS promotion_source text
      CHECK (promotion_source IN ('direct','douyin','xiaohongshu','wechat','bilibili','weibo','other'));
    ALTER TABLE affiliate_settings ADD COLUMN IF NOT EXISTS public_site_url text;
    CREATE TABLE IF NOT EXISTS affiliate_applications (
      id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES users(id), note text NOT NULL,
      status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected')),
      review_note text, reviewed_by uuid REFERENCES admins(id), reviewed_at timestamptz,
      created_at timestamptz NOT NULL DEFAULT now()
    );
    CREATE UNIQUE INDEX IF NOT EXISTS affiliate_one_pending_application ON affiliate_applications(user_id) WHERE status='pending';
    CREATE INDEX IF NOT EXISTS affiliate_application_users ON affiliate_applications(user_id,created_at DESC,id DESC);
    CREATE INDEX IF NOT EXISTS affiliate_application_queue ON affiliate_applications(status,created_at DESC,id DESC);
    CREATE INDEX IF NOT EXISTS promotion_cohort_users ON users(created_at,id);
    CREATE INDEX IF NOT EXISTS promotion_settled_orders ON orders(user_id) WHERE status IN ('paid','refund_pending','refunded');
  `);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[PROMOTION_SCHEMA_VERSION]);
 });
}

async function migrateToolVisibility() {
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if ((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[TOOL_VISIBILITY_SCHEMA_VERSION])).rowCount) return;
  await c.query(`CREATE TABLE IF NOT EXISTS tool_visibility(tool_id text PRIMARY KEY, visible boolean NOT NULL DEFAULT true);
   INSERT INTO tool_visibility(tool_id) SELECT unnest(ARRAY['revision','knit','sketch','recolor','elements','region','swatch','tryon','white','photo','look','outfit','production']) ON CONFLICT DO NOTHING`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[TOOL_VISIBILITY_SCHEMA_VERSION]);
 });
}

async function migrateCustomerSupport() {
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if ((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[CUSTOMER_SUPPORT_VERSION])).rowCount) return;
  await c.query(`
    CREATE TABLE IF NOT EXISTS support_contact(
      singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),
      wechat text NOT NULL DEFAULT '' CHECK(char_length(wechat)<=100),
      qr_png bytea CHECK(octet_length(qr_png) BETWEEN 1 AND 4194304),
      qr_digest text CHECK(qr_digest ~ '^[0-9a-f]{64}$'),
      CHECK((qr_png IS NULL)=(qr_digest IS NULL))
    );
    INSERT INTO support_contact(singleton) VALUES(true) ON CONFLICT(singleton) DO NOTHING;
    CREATE TABLE IF NOT EXISTS support_messages(
      id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      client_id uuid NOT NULL, message text NOT NULL CHECK(char_length(message) BETWEEN 1 AND 2000),
      created_at timestamptz NOT NULL DEFAULT now(),
      reply text CHECK(char_length(reply) BETWEEN 1 AND 2000),
      replied_by uuid REFERENCES admins(id), replied_at timestamptz,
      CHECK((reply IS NULL)=(replied_at IS NULL) AND (reply IS NULL)=(replied_by IS NULL)),
      UNIQUE(user_id,client_id)
    );
    CREATE INDEX IF NOT EXISTS support_messages_owner ON support_messages(user_id,created_at DESC,id DESC);
    CREATE INDEX IF NOT EXISTS support_messages_inbox ON support_messages(created_at DESC,id DESC);
    CREATE INDEX IF NOT EXISTS support_messages_pending ON support_messages(created_at DESC,id DESC) WHERE reply IS NULL;
  `);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[CUSTOMER_SUPPORT_VERSION]);
 });
}

async function migratePackagePricing() {
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if ((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[PACKAGE_PRICING_VERSION])).rowCount) return;
  await c.query(`ALTER TABLE packages ADD COLUMN IF NOT EXISTS original_amount_fen bigint
    CHECK(original_amount_fen IS NULL OR original_amount_fen > amount_fen)`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[PACKAGE_PRICING_VERSION]);
 });
}

async function migrateStudioTools() {
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if ((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[STUDIO_TOOLS_VERSION])).rowCount) return;
  await c.query('ALTER TABLE quotes ALTER COLUMN provider_id DROP NOT NULL');
  await c.query('INSERT INTO tool_visibility(tool_id) SELECT unnest($1::text[]) ON CONFLICT DO NOTHING',[STUDIO_TOOL_IDS]);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[STUDIO_TOOLS_VERSION]);
 });
}

async function migratePromptLibrary() {
 await tx(async c => {
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if ((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[PROMPT_LIBRARY_VERSION])).rowCount) return;
  await c.query(`CREATE TABLE IF NOT EXISTS user_prompt_library (
    id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    name text NOT NULL, body text NOT NULL, created_at timestamptz NOT NULL DEFAULT now()
  );
  CREATE INDEX IF NOT EXISTS user_prompt_library_owner ON user_prompt_library(user_id,created_at DESC,id DESC)`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[PROMPT_LIBRARY_VERSION]);
 });
}

async function migrateMaterialCategories() {
 await tx(async c => {
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if ((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[MATERIAL_CATEGORIES_VERSION])).rowCount) return;
  await c.query(`ALTER TABLE asset_collections ADD COLUMN preset_priority smallint NOT NULL DEFAULT 0;
   CREATE FUNCTION seed_material_categories(owner_id uuid) RETURNS void LANGUAGE sql SET search_path FROM CURRENT AS $seed$
    INSERT INTO asset_collections(id,user_id,kind,name,preset_priority)
    SELECT gen_random_uuid(),owner_id,'material',name,priority
    FROM (VALUES ('服装',6),('模特',5),('面料',4),('花型',3),('Logo',2),('场景',1)) AS presets(name,priority)
    ON CONFLICT(user_id,kind,name) DO UPDATE SET preset_priority=excluded.preset_priority
   $seed$;
   CREATE FUNCTION seed_new_user_material_categories() RETURNS trigger LANGUAGE plpgsql SET search_path FROM CURRENT AS $trigger$
    BEGIN
     PERFORM seed_material_categories(NEW.id);
     RETURN NEW;
    END;
   $trigger$;
   CREATE TRIGGER seed_material_categories_on_signup AFTER INSERT ON users
    FOR EACH ROW EXECUTE FUNCTION seed_new_user_material_categories();
   SELECT seed_material_categories(id) FROM users`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[MATERIAL_CATEGORIES_VERSION]);
 });
}


async function migrateSingleDesign() {
 await tx(async c => {
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if ((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[SINGLE_DESIGN_VERSION])).rowCount) return;
  await c.query("INSERT INTO tool_visibility(tool_id) VALUES('single-design') ON CONFLICT DO NOTHING");
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[SINGLE_DESIGN_VERSION]);
 });
}

async function migrateDesignResources() {
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if ((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[DESIGN_RESOURCES_VERSION])).rowCount) return;
  await c.query(`CREATE TABLE user_design_resources(
   id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
   kind text NOT NULL CHECK(kind IN ('briefs','genes')), name text NOT NULL, fields jsonb NOT NULL,
   updated_at timestamptz NOT NULL DEFAULT now());
   CREATE INDEX design_resources_owner ON user_design_resources(user_id,kind,updated_at DESC,id DESC)`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[DESIGN_RESOURCES_VERSION]);
 });
}

async function migrateBriefPresets() {
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[BRIEF_PRESETS_VERSION])).rowCount)return;
  await c.query(`CREATE TABLE design_brief_presets(
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(), name text UNIQUE NOT NULL,
    fields jsonb NOT NULL, display_order integer NOT NULL)`);
  for(const [index,[name,fields]] of Object.entries(seriesBriefPresets).entries())
   await c.query('INSERT INTO design_brief_presets(name,fields,display_order) VALUES($1,$2,$3)',[name,fields,index]);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[BRIEF_PRESETS_VERSION]);
 });
}


async function migrateInspiration() {
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[INSPIRATION_VERSION])).rowCount)return;
  await c.query('CREATE TABLE design_gene_presets (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), name text UNIQUE NOT NULL, fields jsonb NOT NULL, display_order integer NOT NULL)');
  for (const [i,gene] of seriesGenePresets.entries())
    await c.query('INSERT INTO design_gene_presets(name,fields,display_order) VALUES($1,$2,$3)',[gene.name,gene.fields,i]);
  await c.query("INSERT INTO tool_visibility(tool_id) VALUES('inspiration') ON CONFLICT DO NOTHING");
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[INSPIRATION_VERSION]);
 });
}

async function migrateAdditionalBriefs() {
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[ADDITIONAL_BRIEFS_VERSION])).rowCount)return;
  const {rows:[{next}]}=await c.query('SELECT coalesce(max(display_order),-1)+1 AS next FROM design_brief_presets');
  for(const [index,[name,fields]] of Object.entries(additionalBriefPresets).entries())
   await c.query('INSERT INTO design_brief_presets(name,fields,display_order) VALUES($1,$2,$3)',[name,fields,next+index]);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[ADDITIONAL_BRIEFS_VERSION]);
 });
}

async function migrateBriefNames() {
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[BRIEF_NAMES_VERSION])).rowCount)return;
  await c.query(`UPDATE design_brief_presets p SET name=n.new_name FROM (VALUES
   ('靛蓝器物工装','牛仔工装'),
   ('书脊罗纹针织','秋冬罗纹针织'),
   ('课间采集簿','儿童校园休闲装'),
   ('坐姿衣橱','轮椅通勤服'),
   ('南方夏日男裁','夏季男士商务装'),
   ('可调节孕哺日常','孕期与哺乳服'),
   ('晨间庭院家居服','棉质家居服'),
   ('红土球场俱乐部','网球运动服')
  ) AS n(old_name,new_name) WHERE p.name=n.old_name`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[BRIEF_NAMES_VERSION]);
 });
}

async function migrateGeneLocks() {
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[GENE_LOCKS_VERSION])).rowCount)return;
  await c.query(`CREATE TABLE user_gene_preferences(
    user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE, gene_id uuid NOT NULL,
    locks jsonb NOT NULL, PRIMARY KEY(user_id,gene_id))`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[GENE_LOCKS_VERSION]);
 });
}

async function migrateGenePresetNames() {
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[GENE_NAMES_VERSION])).rowCount)return;
  await c.query(`UPDATE design_gene_presets p SET name=n.new_name FROM (VALUES
   ('雾港通勤','上班通勤装'),
   ('山径轻壳','户外徒步外套'),
   ('海岸亚麻','夏季棉麻休闲装'),
   ('墨影新裁','新中式盘扣装'),
   ('黄铜工坊','复古帆布工装'),
   ('晨练轨迹','弹力健身服'),
   ('剧院夜幕','晚宴礼服'),
   ('校园书房','学院风套装'),
   ('岩层解构','不对称剪裁服装'),
   ('温室植物志','花草刺绣裙'),
   ('北境针织','秋冬羊毛针织衫'),
   ('都市骑行','城市骑行服'),
   ('午后陶室','棉麻围裹工作服'),
   ('雨巷旅行','轻便防雨风衣'),
   ('月光居所','柔软宽松家居服')
  ) AS n(old_name,new_name) WHERE p.name=n.old_name`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[GENE_NAMES_VERSION]);
 });
}

async function migrateUserPhones() {
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if ((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[USER_PHONE_VERSION])).rowCount) return;
  await c.query(`ALTER TABLE users ALTER COLUMN email DROP NOT NULL,
   ADD COLUMN phone text CONSTRAINT users_phone_key UNIQUE,
   ADD CONSTRAINT users_phone_format CHECK (phone ~ '^1[3-9][0-9]{9}$'),
   ADD CONSTRAINT users_login_identifier CHECK (phone IS NOT NULL OR email IS NOT NULL)`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[USER_PHONE_VERSION]);
 });
}

async function migratePhoneCodes() {
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if ((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[PHONE_CODES_VERSION])).rowCount) return;
  await c.query(`CREATE TABLE phone_verifications (
   owner_key text NOT NULL, purpose text NOT NULL, phone text NOT NULL,
   issued_at timestamptz NOT NULL, used boolean NOT NULL DEFAULT false,
   PRIMARY KEY(owner_key,purpose,phone))`);
  await c.query('CREATE INDEX phone_verifications_expiry ON phone_verifications(issued_at)');
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[PHONE_CODES_VERSION]);
 });
}

async function migrateSupportContext() {
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if ((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[SUPPORT_CONTEXT_VERSION])).rowCount) return;
  await c.query(`ALTER TABLE support_messages
    ADD COLUMN order_id uuid REFERENCES orders(id),
    ADD COLUMN job_id uuid REFERENCES jobs(id),
    ADD COLUMN read_at timestamptz,
    ADD CHECK(num_nonnulls(order_id, job_id)<=1),
    ADD CHECK(read_at IS NULL OR replied_at IS NOT NULL);
    CREATE INDEX support_unread ON support_messages(user_id,replied_at DESC,id DESC) WHERE read_at IS NULL AND reply IS NOT NULL;`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[SUPPORT_CONTEXT_VERSION]);
 });
}

async function migratePhoneResets() {
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if ((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[PHONE_RESET_VERSION])).rowCount) return;
  await c.query(`CREATE TABLE phone_password_resets (
   user_id uuid PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
   phone text NOT NULL, digest text NOT NULL, issued_at timestamptz NOT NULL, attempts integer NOT NULL DEFAULT 0)`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[PHONE_RESET_VERSION]);
 });
}

async function migrateRefundNotifications() {
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if ((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[REFUND_NOTIFICATIONS_VERSION])).rowCount) return;
  await c.query(`
    ALTER TABLE refunds ADD COLUMN IF NOT EXISTS customer_update_at timestamptz, ADD COLUMN IF NOT EXISTS customer_read_at timestamptz;
    CREATE OR REPLACE FUNCTION notify_refund_completion() RETURNS trigger LANGUAGE plpgsql AS $$
     BEGIN
      NEW.customer_update_at=now();
      NEW.customer_read_at=NULL;
      RETURN NEW;
     END;
    $$;
    CREATE OR REPLACE TRIGGER refund_completion BEFORE UPDATE OF state ON refunds FOR EACH ROW
      WHEN (OLD.state IS DISTINCT FROM NEW.state AND NEW.state IN ('succeeded','closed'))
      EXECUTE FUNCTION notify_refund_completion();
  `);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[REFUND_NOTIFICATIONS_VERSION]);
 });
}

async function migrateStyleReviews(){
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[STYLE_REVIEWS_VERSION])).rowCount)return;
  await c.query(`CREATE TABLE style_reviews(
   id uuid PRIMARY KEY, style_id uuid NOT NULL REFERENCES asset_collections(id) ON DELETE CASCADE,
   version integer NOT NULL, candidates uuid[] NOT NULL, winner uuid, keep_text text NOT NULL,
   created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(style_id,version));
   CREATE TABLE style_review_links(id uuid PRIMARY KEY, review_id uuid NOT NULL REFERENCES style_reviews(id) ON DELETE CASCADE,
   token text UNIQUE NOT NULL, expires_at timestamptz NOT NULL, revoked boolean NOT NULL DEFAULT false);
   CREATE INDEX style_review_links_review ON style_review_links(review_id);
   CREATE TABLE style_review_responses(id uuid PRIMARY KEY,link_id uuid NOT NULL REFERENCES style_review_links(id) ON DELETE CASCADE,
    choice uuid NOT NULL, annotations jsonb NOT NULL, reviewer text NOT NULL, created_at timestamptz NOT NULL DEFAULT now());
   CREATE INDEX style_review_responses_link ON style_review_responses(link_id,created_at);`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[STYLE_REVIEWS_VERSION]);
 });
}

async function migrateAccountManagement() {
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if ((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[ACCOUNT_MANAGEMENT_VERSION])).rowCount) return;
  await c.query(`CREATE TABLE affiliate_subaccounts (
    user_id uuid PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    agent_id uuid NOT NULL REFERENCES affiliate_agents(id),
    revision uuid NOT NULL
  );
  CREATE INDEX affiliate_subaccounts_agent ON affiliate_subaccounts(agent_id,user_id);
  CREATE INDEX affiliate_customer_orders ON orders(affiliate_agent_id,user_id,id) WHERE affiliate_agent_id IS NOT NULL;
  ALTER TABLE admins ADD COLUMN access_revision uuid NOT NULL DEFAULT gen_random_uuid(),
    ADD COLUMN invite_hash text UNIQUE, ADD COLUMN invite_expires_at timestamptz`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[ACCOUNT_MANAGEMENT_VERSION]);
 });
}

async function migrateDirectDownlines() {
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if ((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[DIRECT_DOWNLINES_VERSION])).rowCount) return;
  // Earlier assignments delegated upward access. Only an explicit downward assignment grants new visibility.
  await c.query(`ALTER TABLE affiliate_subaccounts ADD COLUMN assigned_at timestamptz;
    CREATE VIEW affiliate_direct_members AS
    SELECT s.user_id,s.agent_id,s.assigned_at AS created_at,true AS assigned FROM affiliate_subaccounts s WHERE s.assigned_at IS NOT NULL
    UNION ALL
    SELECT r.user_id,r.agent_id,r.created_at,false FROM affiliate_referrals r
    WHERE NOT EXISTS (SELECT 1 FROM affiliate_subaccounts s WHERE s.user_id=r.user_id AND s.assigned_at IS NOT NULL)`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[DIRECT_DOWNLINES_VERSION]);
 });
}

async function migrateUserNumbers() {
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if ((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[USER_NUMBERS_VERSION])).rowCount) return;
  await c.query(`ALTER TABLE users ADD COLUMN user_number integer
    GENERATED ALWAYS AS IDENTITY (MINVALUE 100000 START WITH 100000) UNIQUE`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[USER_NUMBERS_VERSION]);
 });
}

async function migrateImageReceipts(){
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[IMAGE_RECEIPTS_VERSION])).rowCount)return;
  await c.query('ALTER TABLE async_image_operations ADD COLUMN replay_cipher text, ADD COLUMN failure_code text');
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[IMAGE_RECEIPTS_VERSION]);
 });
}

async function migrateProductionSms() {
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if ((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[PRODUCTION_SMS_VERSION])).rowCount) return;
  await c.query(`ALTER TABLE phone_verifications ADD COLUMN digest text, ADD COLUMN attempts integer NOT NULL DEFAULT 0;
   CREATE TABLE sms_send_limits(bucket text PRIMARY KEY,expires_at timestamptz NOT NULL,requests integer NOT NULL);
   CREATE INDEX sms_send_limits_expiry ON sms_send_limits(expires_at)`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[PRODUCTION_SMS_VERSION]);
 });
}

async function migrateAuditRead() {
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if ((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[AUDIT_READ_VERSION])).rowCount) return;
  await c.query('SELECT pg_advisory_xact_lock(418018)');
  await c.query(`UPDATE admins SET permissions=permissions || '["audit.read"]'::jsonb,
    access_revision=gen_random_uuid() WHERE permissions @> '["users.read","admins.manage"]'::jsonb
    AND NOT (permissions ? 'audit.read')`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[AUDIT_READ_VERSION]);
 });
}

async function migrateJobsCreatedIndex() {
 const version='20261203-jobs-created-index-1';
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if ((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[version])).rowCount) return;
  await c.query('CREATE INDEX IF NOT EXISTS jobs_created ON jobs(created_at DESC,id DESC) INCLUDE (status)');
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[version]);
 });
}

async function migrateDurableQueue(){
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[DURABLE_QUEUE_VERSION])).rowCount)return;
  await c.query(`
   ALTER TABLE jobs ADD COLUMN durable_queue boolean NOT NULL DEFAULT false;
   ALTER TABLE jobs ADD COLUMN queue_expires_at timestamptz;
   ALTER TABLE jobs ADD COLUMN queue_input_bytes bigint NOT NULL DEFAULT 0 CHECK(queue_input_bytes>=0);
   ALTER TABLE jobs ADD COLUMN queue_recognition jsonb;
   CREATE TABLE job_submission_inputs(
    job_id uuid NOT NULL REFERENCES jobs(id) ON DELETE CASCADE,
    input_id text NOT NULL,
    mime text NOT NULL CHECK(mime IN ('image/jpeg','image/png','image/webp')),
    content bytea NOT NULL CHECK(octet_length(content) BETWEEN 1 AND 12582912),
    PRIMARY KEY(job_id,input_id)
   );
   ALTER TABLE job_submission_inputs ALTER COLUMN content SET STORAGE EXTERNAL;
   CREATE INDEX jobs_durable_waiting ON jobs(queued_at,id) INCLUDE (user_id)
    WHERE durable_queue AND status='queued' AND NOT cancel_requested;
   CREATE INDEX jobs_durable_expiring ON jobs(queue_expires_at,id)
    WHERE durable_queue AND status IN ('awaiting_upload','ready','queued');
   CREATE INDEX jobs_durable_storage ON jobs(id) INCLUDE (status,queue_input_bytes)
    WHERE durable_queue AND (queue_input_bytes>0 OR status IN ('awaiting_upload','ready','queued'));
  `);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[DURABLE_QUEUE_VERSION]);
 });
}

async function migrateTemporaryRecordRetention(){
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[TEMPORARY_RECORD_RETENTION_VERSION])).rowCount)return;
  await c.query(`CREATE INDEX IF NOT EXISTS quotes_unconsumed_expiry ON quotes(expires_at,id) WHERE consumed_job_id IS NULL;
    CREATE INDEX IF NOT EXISTS job_items_released_temporary_expiry ON job_items(output_expires,id)
      WHERE state='released' AND output_expires IS NOT NULL;
    CREATE INDEX IF NOT EXISTS asset_members_output_reference ON asset_members(item_id) WHERE item_id IS NOT NULL;`);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[TEMPORARY_RECORD_RETENTION_VERSION]);
 });
}

async function migrateAffiliateSettlements() {
 await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(418017)');
  if ((await c.query('SELECT 1 FROM schema_migrations WHERE version=$1',[AFFILIATE_SETTLEMENT_VERSION])).rowCount) return;
  await c.query(`
   CREATE TABLE affiliate_settlements (
    id uuid PRIMARY KEY,
    agent_id uuid NOT NULL REFERENCES affiliate_agents(id),
    amount_fen bigint NOT NULL CHECK(amount_fen > 0),
    status text NOT NULL DEFAULT 'pending',
    created_by uuid NOT NULL REFERENCES admins(id),
    create_reason text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    resolved_by uuid REFERENCES admins(id),
    resolve_reason text,
    resolved_at timestamptz,
    payout_entry_id uuid UNIQUE REFERENCES affiliate_entries(id),
    CHECK (
     (status='pending' AND resolved_by IS NULL AND resolve_reason IS NULL AND resolved_at IS NULL AND payout_entry_id IS NULL)
     OR (status IN ('paid','cancelled') AND resolved_by IS NOT NULL AND resolve_reason IS NOT NULL AND resolved_at IS NOT NULL
         AND (status='paid')=(payout_entry_id IS NOT NULL))
    )
   );
   CREATE UNIQUE INDEX affiliate_one_pending_settlement ON affiliate_settlements(agent_id) WHERE status='pending';
   CREATE INDEX affiliate_settlements_agent_created ON affiliate_settlements(agent_id,created_at DESC,id DESC);
  `);
  await c.query('INSERT INTO schema_migrations(version) VALUES($1)',[AFFILIATE_SETTLEMENT_VERSION]);
 });
}
