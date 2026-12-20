import { execFileSync } from 'child_process';
import * as fs from 'fs';
import * as path from 'path';

const repositoryRootPath = path.join(__dirname, '..');

type PackageManifest = {
  scripts: Record<string, string>;
  devDependencies: Record<string, string>;
};

const readPackageManifest = (): PackageManifest =>
  JSON.parse(
    fs.readFileSync(path.join(repositoryRootPath, 'package.json'), 'utf-8'),
  );

describe('typescript native compiler', () => {
  test('@typescript/native is the stable TypeScript 7.0.2 package and native-preview is gone', () => {
    const manifest = readPackageManifest();
    expect(manifest.devDependencies['@typescript/native']).toBe(
      'npm:typescript@^7.0.2',
    );
    expect(
      manifest.devDependencies['@typescript/native-preview'],
    ).toBeUndefined();
  });

  test('the build script compiles with tsc and no longer uses tsgo', () => {
    const buildScript = readPackageManifest().scripts.build;
    expect(buildScript.startsWith('tsc -p ./tsconfig.build.json')).toBe(true);
    expect(buildScript).not.toContain('tsgo');
  });

  test('the installed tsc binary executes as stable TypeScript 7.0.2', () => {
    const output = execFileSync(
      path.join(repositoryRootPath, 'node_modules', '.bin', 'tsc'),
      ['--version'],
      { encoding: 'utf-8' },
    );
    expect(output.trim()).toBe('Version 7.0.2');
  });

  test('typescript stays on the TypeScript 6 compatibility API for ts-jest and typescript-eslint', () => {
    const manifest = readPackageManifest();
    expect(manifest.devDependencies.typescript).toBe(
      'npm:@typescript/typescript6@6.0.2',
    );
    const installedVersion: string = require('typescript/package.json').version;
    expect(installedVersion.startsWith('6.')).toBe(true);
  });
});
