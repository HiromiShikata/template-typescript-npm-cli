import * as fs from 'fs';
import * as path from 'path';

type PackageJsonFile = {
  scripts: Record<string, string>;
};

const repositoryRootPath = path.join(__dirname, '..');

const nodeMinimumMajorVersion = 26;

describe('dependency update 20261129 versions', () => {
  test('doctor script requires Node.js 26 or later', () => {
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
