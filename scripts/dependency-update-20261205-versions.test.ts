import * as fs from 'fs';
import * as path from 'path';

type LockfilePackage = {
  version?: string;
};

type PackageLock = {
  packages: Record<string, LockfilePackage>;
};

const repositoryRootPath = path.join(__dirname, '..');

const crossSpawnPackageKey = 'node_modules/cross-spawn';

const crossSpawnMinimumVersion = '7.1.1';

const parseVersion = (version: string): [number, number, number] => {
  const [major, minor, patch] = version.split('.').map(Number);
  return [major, minor, patch];
};

const isAtLeastVersion = (version: string, minimumVersion: string): boolean => {
  const [major, minor, patch] = parseVersion(version);
  const [minimumMajor, minimumMinor, minimumPatch] =
    parseVersion(minimumVersion);

  return (
    major > minimumMajor ||
    (major === minimumMajor && minor > minimumMinor) ||
    (major === minimumMajor && minor === minimumMinor && patch >= minimumPatch)
  );
};

describe('dependency update 20261205 versions', () => {
  test('every cross-spawn entry in the lockfile is at least 7.1.1', () => {
    const packageLock: PackageLock = JSON.parse(
      fs.readFileSync(
        path.join(repositoryRootPath, 'package-lock.json'),
        'utf-8',
      ),
    );
    const crossSpawnEntries = Object.entries(packageLock.packages).filter(
      ([packageKey]) =>
        packageKey === crossSpawnPackageKey ||
        packageKey.endsWith(`/${crossSpawnPackageKey}`),
    );
    expect(crossSpawnEntries.length).toBeGreaterThan(0);
    const outdatedEntries = crossSpawnEntries
      .filter(
        ([, lockfilePackage]) =>
          !isAtLeastVersion(
            lockfilePackage.version ?? '0.0.0',
            crossSpawnMinimumVersion,
          ),
      )
      .map(
        ([packageKey, lockfilePackage]) =>
          `${packageKey}@${lockfilePackage.version}`,
      );
    expect(outdatedEntries).toEqual([]);
  });
});
