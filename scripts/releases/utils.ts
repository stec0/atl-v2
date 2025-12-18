export function semverStringToSemver(s: string) {
  if (!/^v\d+\.\d+\.\d+$/.test(s)) {
    throw new Error('Invalid semver string')
  }
  const versions = s
    .slice(1)
    .split('.')
    .map((n) => parseInt(n))
  if (versions.some((n) => isNaN(n))) {
    throw new Error('Invalid semver string')
  }

  return { major: versions[0], minor: versions[1], patch: versions[2] }
}

export function findLastRelease(releases: string[]) {
  if (releases.some((r) => !/^v\d+\.\d+\.\d+$/.test(r))) {
    throw new Error('Invalid release names')
  }
  if (releases.length === 0) {
    throw new Error('No releases')
  }
  const sortedReleases = [...releases].sort(compareSemverVersions)
  return {
    name: sortedReleases[sortedReleases.length - 1],
    semver: semverStringToSemver(sortedReleases[sortedReleases.length - 1]),
  }
}

/**
 * Compare two semver versions.
 * @param a Semver version
 * @param b Semver version
 * @returns +1 if a > b, -1 if a < b, 0 if a === b
 */
export function compareSemverVersions(a: string, b: string): number {
  if ([a, b].some((r) => !/^v\d+\.\d+\.\d+$/.test(r))) {
    throw new Error('Invalid release names')
  }
  const semverA = semverStringToSemver(a)
  const semverB = semverStringToSemver(b)
  if (semverA.major > semverB.major) {
    return 1
  } else if (semverA.major < semverB.major) {
    return -1
  }
  if (semverA.minor > semverB.minor) {
    return 1
  } else if (semverA.minor < semverB.minor) {
    return -1
  }
  if (semverA.patch > semverB.patch) {
    return 1
  } else if (semverA.patch < semverB.patch) {
    return -1
  }
  return 0
}

type Result<T> =
  | {
      ok: true
      data: T
    }
  | {
      ok: false
      error: Error
    }
/**
 * Converts a promise to a promise of a result.
 * @param promise Promise to convert
 * @returns The result of the promise
 */
export function toResult<T>(promise: Promise<T>): Promise<Result<T>> {
  return promise.then((data) => ({ ok: true as const, data })).catch((error) => ({ ok: false as const, error }))
}
