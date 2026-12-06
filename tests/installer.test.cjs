const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync, spawnSync } = require('node:child_process');
const { test } = require('node:test');

const root = path.join(__dirname, '..');
const installer = fs.readFileSync(path.join(root, 'scripts/install.sh'));

function fixtureCli() {
    const fs = require('node:fs');
    const path = require('node:path');
    const { createHash } = require('node:crypto');
    const { createInterface } = require('node:readline');
    const args = process.argv.slice(2);
    const command = path.basename(process.argv[1]);
    const fixture = process.env.INSTALL_FIXTURE;
    const version = process.env.RELEASE_VERSION;
    const release = path.join(fixture, version);
    const configFile = path.join(process.env.CODEX_HOME, 'config.toml');
    const settings = () => JSON.parse(fs.readFileSync(configFile));

    if (command === 'curl') {
        const base = 'https://github.com/SchSeba/comment-vs-extention/releases';
        const expected = process.env.EXPECT_PIN ? `${base}/download/v${version}` : `${base}/latest/download`;
        if (!args.at(-1).startsWith(`${expected}/local-review.vsix`) ||
            args[args.indexOf('--proto-redir') + 1] !== '=https') process.exit(2);
        const data = args.at(-1).endsWith('.sha256')
            ? `${createHash('sha256').update(process.env.BAD_HASH ? 'tampered' : version).digest('hex')}  local-review.vsix\n`
            : version;
        fs.writeFileSync(args[args.indexOf('--output') + 1], data);
        return;
    }

    if (command === 'unzip') {
        if (args[0] === '-Z1') {
            for (const dir of fs.readdirSync(path.join(release, 'skills'))) console.log(`extension/skills/${dir}/SKILL.md`);
        } else {
            process.stdout.write(fs.readFileSync(path.join(release, args.at(-1).replace(/^extension\//, ''))));
        }
        return;
    }

    if (command === 'npm') {
        const prefix = args[args.indexOf('--prefix') + 1];
        if (prefix !== path.join(process.env.HOME, '.local') || args.at(-1) !== '@openai/codex') process.exit(2);
        fs.mkdirSync(path.join(prefix, 'bin'), { recursive: true });
        fs.copyFileSync(process.argv[1], path.join(prefix, 'bin/codex'));
        return;
    }

    if (command === 'codex') {
        if (args[0] === 'login') process.exit(1);
        if (args[0] === 'mcp') {
            const entry = settings().mcp_servers['local-review'];
            if (!entry) {
                console.error("Error: No MCP server named 'local-review' found.");
                process.exit(1);
            }
            console.log(JSON.stringify({ enabled: entry.enabled ?? true, transport: { type: 'stdio', ...entry } }));
            return;
        }
        if (args[0] !== 'app-server') process.exit(2);
        createInterface({ input: process.stdin }).on('line', line => {
            const request = JSON.parse(line);
            if (request.method === 'initialize') {
                console.log(JSON.stringify({ id: request.id, result: { codexHome: process.env.CODEX_HOME } }));
            }
            if (request.method === 'config/batchWrite') {
                const config = settings();
                const mcp = config.mcp_servers['local-review'] ??= {};
                for (const edit of request.params.edits) {
                    const keys = edit.keyPath.split('.');
                    if (keys[0] !== 'mcp_servers' || keys[1] !== 'local-review') process.exit(2);
                    if (keys[2] === 'env') (mcp.env ??= {})[keys[3]] = edit.value;
                    else mcp[keys[2]] = edit.value;
                }
                fs.writeFileSync(configFile, process.env.BAD_CONFIG ? 'invalid' : JSON.stringify(config));
                console.log(JSON.stringify({ id: request.id, result: { status: 'ok' } }));
            }
        });
        return;
    }

    const editorState = path.join(fixture, 'editor.txt');
    fs.appendFileSync(path.join(fixture, 'editor.log'), `${JSON.stringify([command, ...args])}\n`);
    const extensions = args[args.indexOf('--extensions-dir') + 1];
    const installed = fs.existsSync(editorState) && fs.readFileSync(editorState, 'utf8');
    if (args.includes('--version')) console.log(process.env.EDITOR_VERSION ||
        (command === 'code-server' ? 'code-server 4.141.0 test with Code 1.141.0' : '1.141.0'));
    if (args.includes('--list-extensions') && installed) console.log(`local-review.local-review@${installed}`);
    if (args.includes('--locate-extension')) process.exit(1);
    if (args.includes('--install-extension')) {
        fs.mkdirSync(extensions, { recursive: true });
        fs.cpSync(release, path.join(extensions, `local-review.local-review-${version}`), { recursive: true, verbatimSymlinks: true });
        fs.writeFileSync(editorState, version);
    }
}

function prepare(t, { mcp = {}, editors = ['code-insiders'], bootstrap = false, serverShim = false } = {}) {
    const fixture = fs.mkdtempSync(path.join(os.tmpdir(), 'local-review-installer-test-'));
    t.after(() => fs.rmSync(fixture, { recursive: true, force: true }));
    const home = path.join(fixture, 'home');
    const codexHome = path.join(fixture, 'codex home');
    const bin = path.join(fixture, 'bin');
    const extensions = path.join(fixture, 'editor extensions');
    const editorData = path.join(fixture, 'editor data');
    for (const dir of [home, codexHome, bin]) fs.mkdirSync(dir);
    const cli = `#!/usr/bin/env node\n(${fixtureCli})();\n`;
    for (const command of ['curl', 'unzip', bootstrap ? 'npm' : 'codex', ...editors]) {
        fs.writeFileSync(path.join(bin, command), cli, { mode: 0o700 });
    }
    const remoteBin = path.join(bin, 'remote-cli');
    if (serverShim) {
        fs.mkdirSync(remoteBin);
        fs.writeFileSync(path.join(remoteBin, 'code-server'), '#!/bin/sh\nexit 2\n', { mode: 0o700 });
    }
    fs.symlinkSync(process.execPath, path.join(bin, 'node'));
    const git = execFileSync('sh', ['-c', 'command -v git'], { encoding: 'utf8' }).trim();
    fs.symlinkSync(git, path.join(bin, 'git'));

    const credentials = path.join(codexHome, 'auth.json');
    fs.writeFileSync(credentials, 'fixture credential bytes', { mode: 0o600 });
    const config = { approval_policy: 'on-request', cli_auth_credentials_store: 'file',
        mcp_servers: { unrelated: { url: 'https://example.invalid', enabled: false }, ...mcp } };
    const configFile = path.join(codexHome, 'config.toml');
    fs.writeFileSync(configFile, JSON.stringify(config), { mode: 0o640 });
    for (const version of ['0.2.0', '0.3.0']) {
        const release = path.join(fixture, version);
        fs.mkdirSync(release);
        const pkg = { publisher: 'local-review', name: 'local-review', version, engines: { vscode: '^1.96.0' } };
        fs.writeFileSync(path.join(release, 'package.json'), JSON.stringify(pkg));
        for (const file of ['mcp.cjs', 'review-store.cjs', 'review-context.cjs', 'review-guidance.cjs']) {
            fs.copyFileSync(path.join(root, file), path.join(release, file));
        }
        fs.symlinkSync(path.join(root, 'node_modules'), path.join(release, 'node_modules'));
        for (const name of ['handle-comments', 'clean-review', 'mark-resolved-review']) {
            const dir = path.join(release, 'skills', name);
            fs.mkdirSync(dir, { recursive: true });
            fs.writeFileSync(path.join(dir, 'SKILL.md'), `${name} ${version}\n`);
        }
    }
    const args = ['--profile', 'Review Profile', '--user-data-dir', editorData, '--extensions-dir', extensions];
    function install({ version = '0.2.0', env, flags = args } = {}) {
        return spawnSync('/bin/sh', ['-s', '--', ...flags], { input: installer, encoding: 'utf8', cwd: fixture, timeout: 30_000,
            env: { HOME: home, PATH: serverShim ? `${remoteBin}:${bin}` : bin, CODEX_HOME: codexHome,
                TMPDIR: fixture, INSTALL_FIXTURE: fixture, RELEASE_VERSION: version, ...env } });
    }
    const settings = () => JSON.parse(fs.readFileSync(configFile));
    const log = () => fs.readFileSync(path.join(fixture, 'editor.log'), 'utf8').trim().split('\n').map(line => JSON.parse(line));
    const skill = name => path.join(home, '.agents/skills', name, 'SKILL.md');
    return { args, home, codexHome, config, configFile, credentials, extensions, install, log, settings, skill };
}

function passed(result) {
    assert.equal(result.status, 0, result.error?.message || result.stdout + result.stderr);
}

test('installs from stdin into the selected profile and preserves user settings', t => {
    const fixture = prepare(t);
    passed(fixture.install());
    const { mcp_servers: servers, ...rest } = fixture.settings();
    const { mcp_servers: original, ...originalRest } = fixture.config;
    assert.deepEqual(rest, originalRest);
    assert.deepEqual(servers.unrelated, original.unrelated);
    assert.equal(fs.readFileSync(fixture.credentials, 'utf8'), 'fixture credential bytes');
    assert.equal(fs.statSync(fixture.credentials).mode & 0o777, 0o600);
    assert.equal(fs.statSync(fixture.configFile).mode & 0o777, 0o640);
    assert.equal(servers['local-review'].env.CODEX_HOME, fs.realpathSync(fixture.codexHome));
    assert.equal(fs.realpathSync(servers['local-review'].args[0]),
        fs.realpathSync(path.join(fixture.extensions, 'local-review.local-review-0.2.0/mcp.cjs')));
    for (const call of fixture.log()) assert.deepEqual(call.slice(0, 7), ['code-insiders', ...fixture.args]);
    for (const name of ['handle-comments', 'clean-review', 'mark-resolved-review']) {
        assert.equal(fs.readFileSync(fixture.skill(name), 'utf8'), `${name} 0.2.0\n`);
    }
});

test('reruns idempotently and upgrades the launcher while preserving skill edits and legacy shortcuts', t => {
    const fixture = prepare(t);
    const legacy = path.join(fixture.codexHome, 'skills/mark-resolved-review');
    fs.mkdirSync(legacy, { recursive: true });
    fs.writeFileSync(path.join(legacy, 'SKILL.md'), 'Legacy shortcut');
    passed(fixture.install());
    const config = fixture.settings();
    fs.writeFileSync(fixture.skill('handle-comments'), 'Owner version');
    passed(fixture.install());
    assert.equal(fixture.log().filter(call => call.includes('--install-extension')).length, 1);
    assert.deepEqual(fixture.settings(), config);
    passed(fixture.install({ version: '0.3.0', env: { EXPECT_PIN: '1' }, flags: [...fixture.args, '--version', '0.3.0'] }));
    assert.deepEqual(fixture.settings(), config);
    assert.match(fs.realpathSync(config.mcp_servers['local-review'].args[0]), /local-review\.local-review-0\.3\.0\/mcp\.cjs$/);
    assert.equal(fs.readFileSync(fixture.skill('handle-comments'), 'utf8'), 'Owner version');
    assert.equal(fs.readFileSync(fixture.skill('clean-review'), 'utf8'), 'clean-review 0.3.0\n');
    assert.equal(fs.readFileSync(path.join(legacy, 'SKILL.md'), 'utf8'), 'Legacy shortcut');
    assert.equal(fs.existsSync(fixture.skill('mark-resolved-review')), false);
    const older = fixture.install();
    assert.equal(older.status, 1, older.stderr);
    assert.match(older.stderr, /already has newer Local Review 0\.3\.0/);
});

test('rejects a checksum mismatch before touching editor or user configuration', t => {
    const fixture = prepare(t);
    const result = fixture.install({ env: { BAD_HASH: '1' } });
    assert.equal(result.status, 1, result.stderr);
    assert.match(result.stderr, /SHA-256 verification failed/);
    assert.deepEqual(fixture.settings(), fixture.config);
    assert.equal(fs.existsSync(fixture.extensions), false);
    assert.equal(fs.existsSync(path.join(fixture.codexHome, 'local-review-installer')), false);
});

test('requires an explicit editor when several CLIs exist and rejects an incompatible editor', t => {
    const fixture = prepare(t, { editors: ['code', 'code-insiders'] });
    const ambiguous = fixture.install();
    assert.equal(ambiguous.status, 1, ambiguous.stderr);
    assert.match(ambiguous.stderr, /Choose the workspace editor with --editor/);
    const oldEditor = fixture.install({ env: { EDITOR_VERSION: '1.95.0' }, flags: ['--editor', 'code-insiders', ...fixture.args] });
    assert.equal(oldEditor.status, 1, oldEditor.stderr);
    assert.match(oldEditor.stderr, /requires VS Code \^1\.96\.0/);
    assert.equal(fixture.log().some(call => call.includes('--install-extension')), false);
});

test('leaves unrelated same-name registrations alone and rejects invalid staged config', t => {
    const conflict = prepare(t, { mcp: { 'local-review': { type: 'streamable_http', url: 'https://example.invalid' } } });
    const result = conflict.install();
    assert.equal(result.status, 1, result.stderr);
    assert.match(result.stderr, /disabled or custom local-review MCP entry/);
    assert.deepEqual(conflict.settings(), conflict.config);
    assert.equal(fs.existsSync(conflict.extensions), false);

    const fixture = prepare(t);
    const invalid = fixture.install({ env: { BAD_CONFIG: '1' } });
    assert.equal(invalid.status, 1, invalid.stderr);
    assert.match(invalid.stderr, /Could not read Codex MCP settings/);
    assert.deepEqual(fixture.settings(), fixture.config);
});

test('bootstraps a missing Codex CLI into the user prefix', t => {
    const fixture = prepare(t, { bootstrap: true });
    const result = fixture.install();
    passed(result);
    assert.match(result.stdout, /Installing the Codex CLI under/);
    assert.ok(fs.statSync(path.join(fixture.home, '.local/bin/codex')).isFile());
    assert.ok(fixture.settings().mcp_servers['local-review']);
});

test('uses the code-server service CLI from an integrated terminal', t => {
    const fixture = prepare(t, { editors: ['code', 'code-server'], serverShim: true });
    const flags = fixture.args.slice(2);
    passed(fixture.install({ flags }));
    for (const call of fixture.log()) assert.deepEqual(call.slice(0, 5), ['code-server', ...flags]);
});
