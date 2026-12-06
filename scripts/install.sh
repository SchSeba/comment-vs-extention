#!/bin/sh
# The final main call keeps an incomplete download from starting installation.
main() {
    case ${1-} in
        -h|--help)
            cat <<'HELP'
Usage: sh -s -- [--editor code|code-insiders|code-server] [--profile NAME]
               [--extensions-dir DIR] [--user-data-dir DIR] [--config FILE]
               [--version X.Y.Z]

Run on the workspace host as the editor and Codex user. The default is the
latest published VSIX. Set CODEX_HOME to match the target Codex session.
Use --profile for a desktop profile and --config for a code-server config.
HELP
            return
            ;;
    esac

    if ! command -v node >/dev/null 2>&1 || ! node -e 'process.exit(+process.versions.node.split(".")[0] < 22 ? 1 : 0)'; then
        printf '%s\n' 'Install Node.js 22 or later on this workspace host, put it on PATH, and rerun.' >&2
        return 1
    fi

    node - "$@" <<'INSTALLER'
'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { createHash, randomUUID } = require('node:crypto');
const { spawn, spawnSync } = require('node:child_process');
const { createRequire } = require('node:module');
const { createInterface } = require('node:readline');
const { parseArgs } = require('node:util');

const id = 'local-review.local-review';
const release = 'https://github.com/SchSeba/comment-vs-extention/releases';
const editors = ['code', 'code-insiders', 'code-server'];
const versionPattern = /^\d+\.\d+\.\d+$/;

function fail(message) {
    throw new Error(message);
}

function executable(name, accept = () => true) {
    for (const dir of (process.env.PATH || '').split(path.delimiter)) {
        const candidate = path.resolve(dir, name);
        if (!accept(candidate)) continue;
        try {
            fs.accessSync(candidate, fs.constants.X_OK);
            if (fs.statSync(candidate).isFile()) return candidate;
        } catch (error) {
            if (!['ENOENT', 'ENOTDIR', 'EACCES', 'EPERM'].includes(error.code)) throw error;
        }
    }
}

function run(command, args, options) {
    return spawnSync(command, args, { encoding: 'utf8', timeout: 120_000, ...options });
}

function checked(result, message) {
    if (result.status !== 0) fail(message);
    return result.stdout;
}

function stat(file) {
    return fs.lstatSync(file, { throwIfNoEntry: false });
}

function sha256(content) {
    return createHash('sha256').update(content).digest('hex');
}

function manifest(file) {
    const pkg = JSON.parse(fs.readFileSync(file, 'utf8'));
    return `${pkg.publisher}.${pkg.name}` === id ? pkg : undefined;
}

function compareVersions(left, right) {
    const parts = right.split('.').map(Number);
    const differences = left.split('.').map((part, index) => Number(part) - parts[index]);
    return differences.find(value => value !== 0) || 0;
}

function selectEditor(options) {
    const available = editors.filter(name => executable(name));
    if (options.editor && !editors.includes(options.editor)) fail('Use --editor code, code-insiders, or code-server.');
    // An editor-host CLI on PATH routes to the connected remote window.
    const remote = available.filter(name => executable(name).includes('/remote-cli/'));
    const candidates = options.editor ? [options.editor] : remote.length ? remote : available;
    if (!candidates.length) fail('Open a supported VS Code editor and use its workspace terminal, or put its CLI on PATH.');
    if (candidates.length !== 1) fail(`Found ${candidates.join(', ')}. Choose the workspace editor with --editor.`);
    const [name] = candidates;
    const isServer = name === 'code-server';
    // The code-server integrated terminal puts a remote window shim on PATH.
    // Use the service CLI so its config and directory flags take effect.
    const cli = executable(name, candidate => !isServer || !candidate.includes('/remote-cli/'));
    if (!cli) fail(`Put the ${name} service or desktop CLI on PATH on the workspace host and rerun.`);
    const isRemote = cli.includes('/remote-cli/');
    if (options.profile && (isServer || isRemote)) {
        fail('Use --profile with desktop VS Code. For a remote window, open the target profile and run from its workspace terminal. For code-server, use its data directories.');
    }
    if (options.config && !isServer) fail('--config applies to code-server.');

    const flags = [];
    for (const key of ['profile', 'config', 'user-data-dir', 'extensions-dir']) {
        if (options[key]) flags.push(`--${key}`, key === 'profile' ? options[key] : path.resolve(options[key]));
    }
    return { name, isRemote, isServer, call: (args, settings) => run(cli, [...flags, ...args], settings) };
}

function download(curl, temp, version) {
    const base = version ? `${release}/download/v${version}` : `${release}/latest/download`;
    const archive = path.join(temp, 'local-review.vsix');
    for (const file of [archive, `${archive}.sha256`]) {
        checked(run(curl, ['-qfsSL', '--proto', '=https', '--proto-redir', '=https',
            '--output', file, `${base}/${path.basename(file)}`], { stdio: ['ignore', 'ignore', 'inherit'] }),
        `Could not download ${path.basename(file)}. Check your connection and the published assets at ${release}.`);
    }
    const expected = /^([\da-f]{64})[ \t]+\*?local-review\.vsix$/i.exec(fs.readFileSync(`${archive}.sha256`, 'utf8').trim());
    if (!expected || sha256(fs.readFileSync(archive)) !== expected[1].toLowerCase()) {
        fail('SHA-256 verification failed for local-review.vsix. Retry the official release download before installing.');
    }
    return archive;
}

function readPackage(archive, editor, pinnedVersion) {
    const extract = entry => checked(run('unzip', ['-p', archive, `extension/${entry}`], { encoding: 'buffer' }),
        `The release VSIX is missing ${entry} or could not be read.`);
    const pkg = JSON.parse(extract('package.json'));
    if (`${pkg.publisher}.${pkg.name}` !== id || !versionPattern.test(pkg.version) ||
        (pinnedVersion && pkg.version !== pinnedVersion)) fail('The VSIX does not match the requested Local Review release.');
    if (compareVersions(pkg.version, '0.2.0') < 0) fail('The installer requires Local Review 0.2.0 or later for branch-scoped reviews.');
    const output = checked(editor.call(['--version']), `Could not read the ${editor.name} version.`);
    const editorVersion = (editor.isServer
        ? /\bwith Code (\d+\.\d+\.\d+)\b/.exec(output)
        : /^(\d+\.\d+\.\d+)(?:-insider)?\s*$/m.exec(output))?.[1];
    const range = pkg.engines?.vscode;
    const minimum = /^\^(\d+\.\d+\.\d+)$/.exec(range)?.[1];
    if (!editorVersion) fail(`Could not identify the VS Code version for ${editor.name}. Try the matching workspace CLI.`);
    // The shipped manifest uses a caret range with a nonzero major. The editor
    // still performs its full compatibility check when installing the VSIX.
    if (minimum && (compareVersions(editorVersion, minimum) < 0 || editorVersion.split('.')[0] !== minimum.split('.')[0])) {
        fail(`Local Review ${pkg.version} requires VS Code ${range}. Update ${editor.name} or pass --version for a compatible release.`);
    }
    const mcpHash = sha256(extract('mcp.cjs'));
    const entries = checked(run('unzip', ['-Z1', archive]), 'Could not list the VSIX entries.');
    const skills = entries.split(/\r?\n/).flatMap(entry => {
        const name = /^extension\/skills\/([a-z\d-]+)\/SKILL\.md$/.exec(entry)?.[1];
        return name ? [{ name, content: extract(`skills/${name}/SKILL.md`) }] : [];
    });
    if (!skills.length) fail('The Local Review release did not include any Codex shortcuts.');
    return { version: pkg.version, mcpHash, skills };
}

function installEditor(editor, options, archive, pkg, home) {
    const list = () => checked(editor.call(['--list-extensions', '--show-versions']),
        `Could not list extensions for ${editor.name}. Check the selected workspace host and profile.`)
        .split(/\r?\n/).find(line => line.toLowerCase().startsWith(`${id}@`))?.split('@')[1];

    function locate() {
        const result = editor.call(['--locate-extension', id]);
        const location = result.status === 0 && result.stdout.trim();
        const insiders = editor.name === 'code-insiders';
        const vscodeData = editor.isRemote ? `.vscode-server${insiders ? '-insiders' : ''}` : `.vscode${insiders ? '-insiders' : ''}`;
        const root = options['extensions-dir'] || (editor.isServer
            ? path.join(options['user-data-dir'] || path.join(process.env.XDG_DATA_HOME || path.join(home, '.local/share'), 'code-server'), 'extensions')
            : process.env.VSCODE_EXTENSIONS || (process.env.VSCODE_PORTABLE && path.join(process.env.VSCODE_PORTABLE, 'extensions')) ||
                path.join((editor.isRemote && process.env.VSCODE_AGENT_FOLDER) || path.join(home, vscodeData), 'extensions'));
        const fallback = options['extensions-dir'] || !editor.isServer || !options.config;
        const candidates = path.isAbsolute(location || '') ? [location] : fallback
            ? (stat(root) ? fs.readdirSync(root).filter(name => name === `${id}-${pkg.version}` ||
                name.startsWith(`${id}-${pkg.version}-`)).map(name => path.resolve(root, name)) : []) : [];
        const verified = candidates.filter(candidate => {
            const metadata = path.join(candidate, 'package.json');
            const entry = path.join(candidate, 'mcp.cjs');
            return stat(metadata)?.isFile() && manifest(metadata)?.version === pkg.version &&
                stat(entry)?.isFile() && sha256(fs.readFileSync(entry)) === pkg.mcpHash;
        });
        if (verified.length === 1) return fs.realpathSync(verified[0]);
    }

    const installed = list();
    if (!options.version && versionPattern.test(installed) && compareVersions(installed, pkg.version) > 0) {
        fail(`${editor.name} already has newer Local Review ${installed}. Use --version ${pkg.version} to select this release explicitly.`);
    }
    const existing = installed === pkg.version && locate();
    if (existing) return existing;
    checked(editor.call(['--install-extension', archive, '--force'], { stdio: ['ignore', 'inherit', 'inherit'] }),
        `Installation failed in ${editor.name}. Check editor compatibility or use “Extensions: Install from VSIX…” in the target window.`);
    if (list() !== pkg.version) fail(`The target editor did not list Local Review ${pkg.version}. Check its profile and extension directory.`);
    const location = locate();
    if (!location) fail('Could not verify the installed mcp.cjs. Rerun with --extensions-dir for the target workspace host.');
    return location;
}

function codexCli(home) {
    const bin = path.join(home, '.local/bin/codex');
    const existing = executable('codex') || (fs.existsSync(bin) && bin);
    if (existing) return existing;
    if (!executable('npm')) fail('Install the Codex CLI on this workspace host, or install npm to enable user-level setup.');
    console.log(`Installing the Codex CLI under ${path.join(home, '.local')}.`);
    checked(run('npm', ['install', '--global', '--prefix', path.join(home, '.local'), '@openai/codex'],
        { stdio: ['ignore', 'inherit', 'inherit'] }), 'Codex installation failed. Install the Codex CLI on PATH and rerun.');
    if (!fs.existsSync(bin)) fail('Could not locate the bootstrapped Codex CLI. Install it on PATH and rerun.');
    console.log(`Add ${path.dirname(bin)} to PATH in new shells to run codex.`);
    return bin;
}

function existingServer(codex, context) {
    const result = run(codex, ['mcp', 'get', 'local-review', '--json'], context);
    if (result.status === 0) return JSON.parse(result.stdout);
    if (result.stderr?.includes("Error: No MCP server named 'local-review' found.")) return;
    fail('Could not read Codex MCP settings. Check that the Codex CLI supports `codex mcp get --json` and that its config loads.');
}

function recognizedServer(server, launcher, codexHome) {
    if (!server) return;
    const { transport } = server;
    const [entry] = transport.args || [];
    if (server.enabled && transport.type === 'stdio' &&
        (transport.command === process.execPath || /^node(?:js)?(?:-\d+)?$/.test(path.basename(transport.command))) &&
        transport.args?.length === 1 && path.isAbsolute(entry) &&
        (!transport.env?.CODEX_HOME || transport.env.CODEX_HOME === codexHome)) {
        if (entry === launcher) return;
        // Recognize both an old VSIX path and the code-server image's symlink.
        const target = stat(entry) ? fs.realpathSync(entry) : entry;
        const directory = path.dirname(target);
        if (path.basename(target) === 'mcp.cjs' && (path.basename(directory).startsWith(`${id}-`) ||
            (stat(path.join(directory, 'package.json')) && manifest(path.join(directory, 'package.json'))))) return;
    }
    fail('Codex already has a disabled or custom local-review MCP entry. Review that entry in your Codex configuration before rerunning.');
}

// Codex's config API updates only the launcher fields, including when migrating
// an older direct VSIX registration with user-specified tool or approval settings.
async function editRegistration(codex, context, launcher, codexHome) {
    const server = spawn(codex, ['app-server'], { ...context, stdio: ['pipe', 'pipe', 'ignore'] });
    const lines = createInterface({ input: server.stdout });
    const send = (method, params, id) => server.stdin.write(`${JSON.stringify({ method, params, id })}\n`);
    const message = 'Could not update the Local Review MCP entry. Update the Codex CLI or use the manual registration steps.';
    const edits = Object.entries({ command: process.execPath, args: [launcher], 'env.CODEX_HOME': codexHome })
        .map(([key, value]) => ({ keyPath: `mcp_servers.local-review.${key}`, value, mergeStrategy: 'upsert' }));
    try {
        await new Promise((resolve, reject) => {
            const timer = setTimeout(() => reject(new Error(message)), 15_000);
            const finish = error => {
                clearTimeout(timer);
                if (error) reject(new Error(message));
                else resolve();
            };
            server.on('error', finish);
            server.on('exit', () => finish(true));
            server.stdin.on('error', finish);
            lines.on('line', line => {
                let response;
                try { response = JSON.parse(line); } catch { return; }
                if (response.id === 1) {
                    if (response.error || response.result?.codexHome !== context.env.CODEX_HOME) return finish(true);
                    send('initialized');
                    send('config/batchWrite', { edits }, 2);
                }
                if (response.id === 2) finish(response.error || response.result?.status !== 'ok' || response.result.overriddenMetadata);
            });
            send('initialize', { clientInfo: { name: 'local-review-installer', version: '1.0.0' } }, 1);
        });
    } finally {
        lines.close();
        server.stdin.end();
        server.kill();
    }
}

async function writeRegistration(codex, context, launcher, codexHome, configured) {
    // Verify the edited TOML in a private staging home before publishing. Some
    // Codex versions can generate invalid TOML when expanding an inline table.
    const config = path.join(codexHome, 'config.toml');
    const existing = stat(config) && fs.realpathSync(config);
    const target = existing || config;
    const bytes = existing && fs.readFileSync(target);
    const staging = fs.realpathSync(fs.mkdtempSync(path.join(context.cwd, 'codex-')));
    const stagedConfig = path.join(staging, 'config.toml');
    if (bytes) fs.writeFileSync(stagedConfig, bytes);

    const staged = { ...context, env: { ...context.env, CODEX_HOME: staging } };
    await editRegistration(codex, staged, launcher, codexHome);
    if (!configured(existingServer(codex, staged))) fail('Could not verify the staged Codex registration. Use the manual setup steps.');
    const latest = stat(config) && fs.realpathSync(config);
    if (latest !== existing || (latest && !bytes.equals(fs.readFileSync(latest)))) {
        fail('Codex config changed during setup. Rerun the installer.');
    }
    const mode = (latest ? fs.statSync(latest).mode : 0o600) & 0o777;
    publish(target, temp => {
        fs.copyFileSync(stagedConfig, temp, fs.constants.COPYFILE_EXCL);
        fs.chmodSync(temp, mode);
    });
}

async function probeMcp(extension, entry, version, context) {
    const bundled = createRequire(path.join(extension, 'package.json'));
    const { Client } = bundled('@modelcontextprotocol/sdk/client/index.js');
    const { StdioClientTransport } = bundled('@modelcontextprotocol/sdk/client/stdio.js');
    const client = new Client({ name: 'local-review-installer', version: '1.0.0' });
    const transport = new StdioClientTransport({ command: process.execPath, args: [entry], ...context, stderr: 'inherit' });
    try {
        await client.connect(transport, { timeout: 10_000 });
        const { tools } = await client.listTools({}, { timeout: 10_000 });
        const info = client.getServerVersion();
        if (info?.name !== 'local-review' || info.version !== version ||
            !tools.some(tool => tool.name === 'list_pending_comments' && tool.inputSchema.properties?.scope)) {
            fail('The installed Local Review MCP server did not report the expected version and tools.');
        }
    } finally {
        await client.close();
    }
}

function publish(destination, write) {
    const temp = `${destination}.${randomUUID()}`;
    try {
        write(temp);
        fs.renameSync(temp, destination);
    } finally {
        if (stat(temp)) fs.unlinkSync(temp);
    }
}

function installSkills(skills, home, codexHome, state) {
    const destination = path.join(home, '.agents/skills');
    for (const { name, content } of skills) {
        const legacy = path.join(codexHome, 'skills', name);
        const directory = path.join(destination, name);
        const file = path.join(directory, 'SKILL.md');
        const savedHash = path.join(state, `${name}.sha256`);
        const current = stat(file);
        const baseline = stat(savedHash) && fs.readFileSync(savedHash, 'utf8');
        const hash = sha256(content);
        const currentHash = current?.isFile() && sha256(fs.readFileSync(file));
        if (stat(legacy) || stat(directory)?.isSymbolicLink() ||
            (current && currentHash !== hash && currentHash !== baseline)) {
            console.log(`Preserved existing Codex shortcut ${name}.`);
            continue;
        }
        fs.mkdirSync(directory, { recursive: true });
        if (!current) fs.writeFileSync(file, content, { flag: 'wx' });
        else if (currentHash !== hash) publish(file, temp => fs.writeFileSync(temp, content, { mode: current.mode & 0o777 }));
        if (baseline !== hash) publish(savedHash, temp => fs.writeFileSync(temp, hash));
    }
}

async function install() {
    const { values: options } = parseArgs({ args: process.argv.slice(2), options: {
        editor: { type: 'string' }, profile: { type: 'string' }, config: { type: 'string' },
        'extensions-dir': { type: 'string' }, 'user-data-dir': { type: 'string' }, version: { type: 'string' }
    } });
    if (options.version !== undefined && !versionPattern.test(options.version)) fail('Pass a published version as --version X.Y.Z.');
    if (process.env.SUDO_USER && process.getuid() === 0) fail('Run as the workspace editor and Codex user without sudo.');
    for (const command of ['curl', 'unzip', 'git']) {
        if (!executable(command)) fail(`Install ${command} on this workspace host and rerun.`);
    }
    const home = os.homedir();
    const editor = selectEditor(options);
    const temp = fs.mkdtempSync(path.join(os.tmpdir(), 'local-review-install-'));
    let lock;
    try {
        const archive = download(executable('curl'), temp, options.version);
        const pkg = readPackage(archive, editor, options.version);
        const config = path.resolve(process.env.CODEX_HOME || path.join(home, '.codex'));
        fs.mkdirSync(config, { recursive: true });
        const codexHome = fs.realpathSync(config);
        const context = { cwd: temp, env: { ...process.env, CODEX_HOME: codexHome } };
        const state = path.join(codexHome, 'local-review-installer');
        fs.mkdirSync(state, { recursive: true });
        const lockPath = path.join(state, 'lock');
        try { fs.mkdirSync(lockPath); } catch (error) {
            if (error.code !== 'EEXIST') throw error;
            fail(`Another installer holds ${lockPath}. If it was interrupted and has exited, remove that empty directory and rerun.`);
        }
        lock = lockPath;
        const launcher = path.join(state, 'mcp.cjs');
        if (stat(launcher) && !stat(launcher).isSymbolicLink()) fail(`Cannot use ${launcher}. The installer requires a symlink at that path.`);
        const codex = codexCli(home);
        recognizedServer(existingServer(codex, context), launcher, codexHome);
        const extension = installEditor(editor, options, archive, pkg, home);
        const entry = path.join(extension, 'mcp.cjs');
        try {
            await probeMcp(extension, entry, pkg.version, context);
        } catch (error) {
            fail(`Could not start the installed Local Review MCP server: ${error.message}`);
        }
        const server = existingServer(codex, context);
        recognizedServer(server, launcher, codexHome);
        if (!stat(launcher) || fs.readlinkSync(launcher) !== entry) publish(launcher, file => fs.symlinkSync(entry, file));
        const configured = ({ enabled, transport } = {}) => enabled && transport.command === process.execPath &&
            transport.args?.length === 1 && transport.args[0] === launcher && transport.env?.CODEX_HOME === codexHome;
        if (!configured(server)) await writeRegistration(codex, context, launcher, codexHome, configured);
        if (!configured(existingServer(codex, context))) fail('Codex did not report the expected Local Review MCP launcher. Check for a config override.');
        installSkills(pkg.skills, home, codexHome, state);
        console.log(`Installed and verified Local Review ${pkg.version} in ${editor.name}${options.profile ? ` (profile ${options.profile})` : ''}.`);
        console.log(`Codex MCP: ${codexHome} → ${entry}`);
        if (run(codex, ['login', 'status'], context).status !== 0) console.log('Sign in with `codex login` or sign in from the official Codex sidebar.');
        console.log('Run “Developer: Reload Window”, then start or resume Codex from the worktree. Check /mcp and /skills.');
    } finally {
        if (lock) fs.rmdirSync(lock);
        fs.rmSync(temp, { recursive: true, force: true });
    }
}

process.umask(0o077);
install().catch(error => {
    console.error(`Local Review: ${error.message}`);
    process.exitCode = 1;
});
INSTALLER
}

main "$@"
