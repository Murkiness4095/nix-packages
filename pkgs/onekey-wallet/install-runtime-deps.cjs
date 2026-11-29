const fs = require('node:fs');
const path = require('node:path');
const { createRequire } = require('node:module');

const [, , sourceApp, targetApp] = process.argv;
const sourceRoot = fs.realpathSync('.');
const packages = new Set();

function manifest(directory) {
  return JSON.parse(fs.readFileSync(path.join(directory, 'package.json'), 'utf8'));
}

function supported(values, current) {
  if (!values) return true;
  return !values.includes(`!${current}`) &&
    (values.every((value) => value.startsWith('!')) || values.includes(current));
}

function installDependencies(source, target, extraOptional = []) {
  const pkg = manifest(source);
  const optional = { ...pkg.optionalDependencies };
  const dependencies = {
    ...pkg.peerDependencies,
    ...pkg.dependencies,
    ...optional,
    ...Object.fromEntries(extraOptional.map((name) => [name, '*'])),
  };
  const requireFrom = createRequire(path.join(source, 'package.json'));

  for (const name of Object.keys(dependencies)) {
    const isOptional = Object.hasOwn(optional, name) ||
      name.startsWith('passport-desktop-win32-') ||
      extraOptional.includes(name) ||
      (!Object.hasOwn(pkg.dependencies || {}, name) &&
        Object.hasOwn(pkg.peerDependencies || {}, name));
    const modules = requireFrom.resolve.paths(name) || [];
    const found = modules.map((directory) => path.join(directory, name))
      .find((directory) => fs.existsSync(path.join(directory, 'package.json')));
    if (!found) {
      if (isOptional) continue;
      throw new Error(`Missing runtime dependency ${name} required by ${pkg.name}`);
    }

    const original = fs.realpathSync(found);
    const relative = path.relative(sourceRoot, original);
    if (relative.startsWith('..') || !relative.split(path.sep).includes('node_modules')) {
      throw new Error(`Unexpected runtime dependency location: ${original}`);
    }
    const dependency = manifest(original);
    if (!supported(dependency.os, process.platform) ||
        !supported(dependency.cpu, process.arch)) {
      if (isOptional) continue;
      throw new Error(`Unsupported runtime dependency ${name} on ${process.platform}/${process.arch}`);
    }

    // Use a flat directory of package instances so different versions can coexist
    // without a package's nested node_modules overwriting another instance.
    const installed = path.join(targetApp, '.runtime-dependencies', encodeURIComponent(relative));
    if (!packages.has(original)) {
      packages.add(original);
      fs.mkdirSync(path.dirname(installed), { recursive: true });
      fs.cpSync(original, installed, {
        recursive: true,
        verbatimSymlinks: true,
        filter(file) {
          if (file === original) return true;
          if (path.basename(file) === 'node_modules') return false;
          const prebuild = path.relative(original, file).split(path.sep);
          const target = prebuild[prebuild.indexOf('prebuilds') + 1];
          return !prebuild.includes('prebuilds') || !target ||
            !/^(android|darwin|linux|win32)-/.test(target) ||
            target === `linux-${process.arch}`;
        },
      });
      installDependencies(original, installed);
    }
    const link = path.join(target, 'node_modules', name);
    fs.mkdirSync(path.dirname(link), { recursive: true });
    fs.symlinkSync(path.relative(path.dirname(link), installed), link);
  }
}

installDependencies(path.resolve(sourceApp), path.resolve(targetApp), ['bufferutil', 'utf-8-validate']);
console.log(`Installed ${packages.size} desktop runtime package instances`);
