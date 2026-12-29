import * as fs from 'fs';
import * as path from 'path';

const isAtLeastVersion = (version: string, minimum: string): boolean => {
  const [major, minor, patch] = version.split('.').map(Number);
  const [minimumMajor, minimumMinor, minimumPatch] = minimum
    .split('.')
    .map(Number);
  return (
    major > minimumMajor ||
    (major === minimumMajor && minor > minimumMinor) ||
    (major === minimumMajor && minor === minimumMinor && patch >= minimumPatch)
  );
};

const readInstalledVersion = (packageName: string): string => {
  const packageJsonPath = path.join(
    __dirname,
    '..',
    'node_modules',
    ...packageName.split('/'),
    'package.json',
  );
  return (
    JSON.parse(fs.readFileSync(packageJsonPath, 'utf-8')) as {
      version: string;
    }
  ).version;
};

describe('dependency update 20261229 versions', () => {
  test('minimatch version is at least 11.0.22', () => {
    expect(isAtLeastVersion(readInstalledVersion('minimatch'), '11.0.22')).toBe(
      true,
    );
  });

  test('glob version is at least 15.0.10', () => {
    expect(isAtLeastVersion(readInstalledVersion('glob'), '15.0.10')).toBe(
      true,
    );
  });

  test('@typescript-eslint/eslint-plugin version is at least 8.77.0', () => {
    expect(
      isAtLeastVersion(
        readInstalledVersion('@typescript-eslint/eslint-plugin'),
        '8.77.0',
      ),
    ).toBe(true);
  });

  test('@typescript-eslint/parser version is at least 8.77.0', () => {
    expect(
      isAtLeastVersion(
        readInstalledVersion('@typescript-eslint/parser'),
        '8.77.0',
      ),
    ).toBe(true);
  });

  test('typescript-eslint version is at least 8.77.0', () => {
    expect(
      isAtLeastVersion(readInstalledVersion('typescript-eslint'), '8.77.0'),
    ).toBe(true);
  });
});
