import { spawnSync } from 'node:child_process';
import {
	copyFile,
	mkdir,
	mkdtemp,
	readdir,
	readFile,
	rm,
	symlink,
	writeFile,
} from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseEnv } from 'node:util';

import { approvedTargets, neonEnvironment } from './neon-environment-fixtures.js';

async function readRootFile(name: string): Promise<string> {
	return readFile(new URL(`../../${name}`, import.meta.url), 'utf8');
}

describe('two-branch Neon workflow', () => {
	it('provides exactly two environment examples with one pooled/direct pair each', async () => {
		const files = await readdir(new URL('../../', import.meta.url));
		expect(
			files.filter((file) => file.startsWith('.env') && file.endsWith('.example')).sort(),
		).toEqual(['.env.local.example', '.env.production.example']);
		for (const [file, selected] of [
			['.env.local.example', 'development'],
			['.env.production.example', 'production'],
		]) {
			if (file === undefined) throw new Error('Missing environment example.');
			const values = parseEnv(await readRootFile(file));
			expect(Object.keys(values).sort()).toEqual([
				'DATABASE_URL',
				'DIRECT_DATABASE_URL',
				'NODE_ENV',
			]);
			expect(values.NODE_ENV).toBe(selected);
			const pooled = new URL(values.DATABASE_URL ?? '');
			const direct = new URL(values.DIRECT_DATABASE_URL ?? '');
			expect(pooled.pathname).toBe(direct.pathname);
			expect(pooled.username).toBe(direct.username);
			expect(pooled.password).toBe(direct.password);
			expect(pooled.hostname).not.toBe(direct.hostname);
			expect(pooled.searchParams.get('sslmode')).toBe('verify-full');
			expect(direct.searchParams.get('sslmode')).toBe('verify-full');
		}
	});

	it('keeps default tests offline and exposes explicit guarded migration targets', async () => {
		const manifest: unknown = JSON.parse(await readRootFile('package.json'));
		expect(manifest).toMatchObject({
			scripts: {
				test: 'node --experimental-vm-modules ./node_modules/jest/bin/jest.js --config jest.config.cjs --selectProjects unit --runInBand',
				'test:integration': 'node scripts/run-integration-tests.mjs',
				'migration:preflight': 'node scripts/database-command.mjs development preflight',
				'migration:diff': 'node scripts/database-command.mjs development diff',
				'migration:review': 'node scripts/database-command.mjs development review',
				'migration:deploy': 'node scripts/database-command.mjs development deploy',
				'migration:production:deploy': 'node scripts/database-command.mjs production deploy',
			},
		});
		const config = await readRootFile('prisma.config.ts');
		expect(config).toContain('connection.directDatabaseUrl');
		expect(config).not.toContain('shadowDatabaseUrl');
		const ci = await readRootFile('.github/workflows/ci-cd.yml');
		expect(ci).not.toContain('DATABASE_URL:');
	});

	it('runs preflight and rejects production settings before starting Prisma', async () => {
		const root = await mkdtemp(join(tmpdir(), 'akiba-migration-guard-'));
		try {
			await mkdir(join(root, 'scripts'));
			await mkdir(join(root, 'node_modules', 'prisma', 'build'), { recursive: true });
			for (const script of ['database-command.mjs', 'neon-environment.mjs']) {
				await copyFile(
					new URL(`../../scripts/${script}`, import.meta.url),
					join(root, 'scripts', script),
				);
			}
			await symlink(
				fileURLToPath(new URL('../../node_modules/dotenv', import.meta.url)),
				join(root, 'node_modules', 'dotenv'),
				'junction',
			);
			await writeFile(join(root, 'neon.environments.json'), JSON.stringify(approvedTargets));
			await writeFile(
				join(root, 'node_modules', 'prisma', 'build', 'index.js'),
				"console.error('PRISMA_STARTED');\n",
			);
			const run = (action: string, branch: 'development' | 'production') =>
				spawnSync(
					process.execPath,
					[join(root, 'scripts', 'database-command.mjs'), 'development', action],
					{
						cwd: root,
						encoding: 'utf8',
						env: { ...neonEnvironment(branch), NODE_ENV: 'development' },
						timeout: 5000,
					},
				);
			const valid = run('preflight', 'development');
			expect(valid.status).toBe(0);
			expect(valid.stdout).toContain('approved development Neon endpoint');
			expect(valid.stderr).toBe('');
			expect(run('status', 'development').stderr).toContain('PRISMA_STARTED');

			for (const action of ['preflight', 'status', 'deploy', 'check']) {
				const invalid = run(action, 'production');
				expect(invalid.status).toBe(1);
				expect(invalid.stderr).toContain('approved production endpoint');
				expect(invalid.stderr).toContain('Connection URL source: injected environment variables.');
				expect(invalid.stderr).not.toMatch(/PRISMA_STARTED|postgresql:|synthetic-password/u);
			}
		} finally {
			await rm(root, { recursive: true, force: true });
		}
	});
});
