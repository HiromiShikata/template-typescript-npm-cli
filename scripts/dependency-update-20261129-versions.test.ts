import * as fs from 'fs';
import * as path from 'path';

type InstalledPackageManifest = {
  version: string;
};

type PackageLockFile = {
  packages: Record<string, { version: string } | undefined>;
};

type PackageJsonFile = {
  scripts: Record<string, string>;
};

const repositoryRootPath = path.join(__dirname, '..');

const parseVersionSegments = (version: string): number[] =>
  version.split('.').map(Number);

const isVersionAtLeast = (version: string, minimumVersion: string): boolean => {
  const versionSegments = parseVersionSegments(version);
  const minimumVersionSegments = parseVersionSegments(minimumVersion);
  for (let index = 0; index < minimumVersionSegments.length; index++) {
    const segmentDifference =
      (versionSegments[index] ?? 0) - minimumVersionSegments[index];
    if (segmentDifference !== 0) {
      return segmentDifference > 0;
    }
  }
  return true;
};

const semanticReleaseMinimumVersion = '26.0.1';
const nodeMinimumMajorVersion = 26;

describe('dependency update 20261129 versions', () => {
  test('installed semantic-release is at least 26.0.1', () => {
    const installedPackageManifest: InstalledPackageManifest = JSON.parse(
      fs.readFileSync(
        path.join(
          repositoryRootPath,
          'node_modules',
          'semantic-release',
          'package.json',
        ),
        'utf-8',
      ),
    );
    expect(
      isVersionAtLeast(
        installedPackageManifest.version,
        semanticReleaseMinimumVersion,
      ),
    ).toBe(true);
  });

  test('package-lock.json resolves semantic-release at least 26.0.1', () => {
    const packageLockFile: PackageLockFile = JSON.parse(
      fs.readFileSync(
        path.join(repositoryRootPath, 'package-lock.json'),
        'utf-8',
      ),
    );
    const resolvedVersion =
      packageLockFile.packages['node_modules/semantic-release']?.version ??
      null;
    expect(resolvedVersion).not.toBeNull();
    expect(
      isVersionAtLeast(
        resolvedVersion ?? '0.0.0',
        semanticReleaseMinimumVersion,
      ),
    ).toBe(true);
  });

  test('doctor script requires Node.js 26 or later, the minimum for semantic-release 26', () => {
    const packageJsonFile: PackageJsonFile = JSON.parse(
      fs.readFileSync(path.join(repositoryRootPath, 'package.json'), 'utf-8'),
    );
    const doctorNodeVersionScript =
      packageJsonFile.scripts['doctor:node-version'] ?? '';
    const requiredNodeMajorVersion = Number(
      /--node\s+(\d+)/.exec(doctorNodeVersionScript)?.[1] ?? NaN,
    );
    expect(requiredNodeMajorVersion).toBeGreaterThanOrEqual(
      nodeMinimumMajorVersion,
    );
  });
});
