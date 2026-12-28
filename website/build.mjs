import { copyFile, mkdir, readFile, rm, writeFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';

process.chdir(fileURLToPath(new URL('.', import.meta.url)));

// 版本与最低系统版本沿用打包事实源，不另维护站点副本。
const script = await readFile('../scripts/build_app.sh', 'utf8');
const version = script.match(/^VERSION='([0-9]+\.[0-9]+\.[0-9]+)'/m)?.[1];
if (!version) throw new Error('无法从 scripts/build_app.sh 读取 VERSION');
const minimum = script.match(/<key>LSMinimumSystemVersion<\/key><string>([0-9.]+)<\/string>/)?.[1];
if (!minimum) throw new Error('无法从 scripts/build_app.sh 读取 LSMinimumSystemVersion');

const owner = process.env.VERCEL_GIT_REPO_OWNER;
const slug = process.env.VERCEL_GIT_REPO_SLUG;
if (Boolean(owner) !== Boolean(slug)) throw new Error('Vercel 仓库所属账号与仓库名必须同时提供');
if (owner && (!/^[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?$/.test(owner)
  || !/^[A-Za-z0-9_.-]+$/.test(slug) || ['.', '..'].includes(slug))) {
  throw new Error('Vercel GitHub 仓库信息无效');
}
const repository = owner ? `${owner}/${slug}` : 'EchoJamie/TuckBar';

for (const file of ['../Assets/Brand/MenuBar-Tucked@2x.png', '../Assets/Brand/MenuBar-Expanded@2x.png',
  '../Assets/Brand/AppIcon.iconset/icon_128x128@2x.png', 'index.html', 'style.css']) {
  await readFile(file);
}

const page = (await readFile('index.html', 'utf8'))
  .replaceAll('{{version}}', version)
  .replaceAll('{{macOS}}', minimum.replace(/\.0$/, ''))
  .replaceAll('https://github.com/EchoJamie/TuckBar', `https://github.com/${repository}`);

await rm('dist', { recursive: true, force: true });
await mkdir('dist/assets', { recursive: true });
await copyFile('style.css', 'dist/style.css');
await copyFile('../Assets/Brand/MenuBar-Tucked@2x.png', 'dist/assets/menubar-tucked.png');
await copyFile('../Assets/Brand/MenuBar-Expanded@2x.png', 'dist/assets/menubar-expanded.png');
await copyFile('../Assets/Brand/AppIcon.iconset/icon_128x128@2x.png', 'dist/assets/icon.png');
await writeFile('dist/index.html', page);
console.log(`TuckBar 官网已生成到 website/dist/（v${version}，macOS ${minimum.replace(/\.0$/, '')}，${repository}）`);
