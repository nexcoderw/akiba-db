import { randomUUID } from 'node:crypto';
import pg from 'pg';

import {
	loadNeonEnvironment,
	NeonEnvironmentError,
	neonCommandErrorMessage,
} from './neon-environment.mjs';

const plans = [
	{ slug: 'starter', name: 'Starter', description: 'A starting tier for new organizations.' },
	{ slug: 'standard', name: 'Standard', description: 'A tier for established small teams.' },
	{ slug: 'growth', name: 'Growth', description: 'A tier for growing organizations.' },
	{
		slug: 'professional',
		name: 'Professional',
		description: 'A tier for established organizations with larger teams.',
	},
	{ slug: 'enterprise', name: 'Enterprise', description: 'A tier for enterprise organizations.' },
];
const uuid = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/iu;

async function seed() {
	const [target, actor, ...extra] = process.argv.slice(2);
	if (
		(target !== 'development' && target !== 'production') ||
		!actor ||
		!uuid.test(actor) ||
		extra.length
	) {
		throw new NeonEnvironmentError(
			'Usage: node scripts/seed-subscription-plans.mjs <development|production> <platform-owner-staff-id>',
		);
	}

	const config = loadNeonEnvironment(target);
	const client = new pg.Client({
		connectionString: config.directDatabaseUrl,
		connectionTimeoutMillis: 10_000,
	});
	const requestId = `seed_${randomUUID()}`;
	const created = [];
	const skipped = [];

	try {
		await client.connect();
		await client.query('BEGIN');
		await client.query("SET LOCAL lock_timeout = '5s'");
		await client.query("SET LOCAL statement_timeout = '10s'");

		const identity = await client.query(
			'SELECT 1 WHERE current_database() = $1 AND current_user = $2 AND session_user = $2',
			[config.databaseName, config.databaseUser],
		);
		if (identity.rowCount !== 1) {
			throw new NeonEnvironmentError(
				'The connected database identity did not match the selected target.',
			);
		}

		const owner = await client.query(
			`SELECT 1
			FROM public.platform_staff s
			JOIN public.users u ON u.id = s.user_id
			JOIN public.platform_staff_roles sr ON sr.platform_staff_id = s.id
			JOIN public.platform_roles r ON r.id = sr.platform_role_id
			WHERE s.id = $1::uuid AND s.status = 'active'
				AND u.status = 'active' AND u.email_verified_at IS NOT NULL
				AND r.key = 'platform.owner' AND r.is_system
			FOR SHARE OF s, u, sr, r`,
			[actor],
		);
		if (owner.rowCount !== 1) {
			throw new NeonEnvironmentError(
				'Supply the staff ID of an active, verified Platform Owner on this target.',
			);
		}

		for (const { slug, name, description } of plans) {
			const result = await client.query(
				`WITH new_plan AS (
					INSERT INTO public.platform_subscription_plans (id, slug)
					VALUES ($1::uuid, $2)
					ON CONFLICT (slug) DO NOTHING
					RETURNING id
				), new_draft AS (
					INSERT INTO public.platform_subscription_plan_versions
						(id, plan_id, version, name, description)
					SELECT $3::uuid, id, 1, $4, $5 FROM new_plan
					RETURNING id
				)
				INSERT INTO public.platform_subscription_audit_events
					(id, actor_platform_staff_id, request_id, action, plan_version_id)
				SELECT $6::uuid, $7::uuid, $8, 'draft_created', id FROM new_draft`,
				[randomUUID(), slug, randomUUID(), name, description, randomUUID(), actor, requestId],
			);
			if (result.rowCount === 1) created.push(slug);
			else skipped.push(slug);
		}

		await client.query('COMMIT');
		process.stdout.write(`${JSON.stringify({ target, requestId, created, skipped })}\n`);
	} finally {
		// Closing the connection rolls back any uncommitted work after a failure.
		await client.end();
	}
}

await seed().catch((error) => {
	process.stderr.write(`${neonCommandErrorMessage(error)}\n`);
	process.exitCode = 1;
});
