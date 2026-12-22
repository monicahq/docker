#!/bin/bash
set -euo pipefail
set -x

self="$(basename "$BASH_SOURCE")"
cd "$(dirname "$(readlink -f "$BASH_SOURCE")")"
defaultVariant='apache'

# Get the most recent commit which modified any of "$@".
fileCommit() {
	git log -1 --format='format:%H' HEAD -- "$@"
}

# Get the most recent commit which modified "$1/Dockerfile" or any file that
# the Dockerfile copies into the rootfs (with COPY).
dockerfileCommit() {
	local dir="$1"; shift
	(
		cd "$dir";
		fileCommit Dockerfile \
			$(git show HEAD:./Dockerfile | awk '
				toupper($1) == "COPY" {
					for (i = 2; i < NF; i++)
							print $i;
				}
			')
	)
}

getArches() {
	local repo="$1"; shift
	local officialImagesUrl='https://github.com/docker-library/official-images/raw/master/library/'

	eval "declare -g -A parentRepoToArches=( $(
		find -maxdepth 3 -name 'Dockerfile' -exec awk '
				toupper($1) == "FROM" && $2 !~ /^('"$repo"'|scratch|microsoft\/[^:]+)(:|$)/ {
					print "'"$officialImagesUrl"'" $2
				}
			' '{}' + \
			| sort -u \
			| xargs ./bashbrew cat --format '[{{ .RepoName }}:{{ .TagName }}]="{{ join " " .TagEntry.Architectures }}"'
	) )"
}
getArches 'monica'

# Header.
cat <<-EOH
# This file is generated via https://github.com/monicahq/docker/blob/$(fileCommit "$self")/$self
Maintainers: Alexis Saettler <alexis@saettler.org> (@asbiin)
GitRepo: https://github.com/monicahq/docker.git
GitFetch: refs/heads/main
EOH

# prints "$2$1$3$1...$N"
join() {
	local sep="$1"; shift
	local out; printf -v out "${sep//%/%%}%s" "$@"
	echo "${out#$sep}"
}

SEARCHFOR="Upgrade available - the latest version is "
latest="$(gh api repos/monicahq/monica/releases/latest --jq '.tag_name' | cut -c 2-)"

releases=( */ )
releases=( "${releases[@]%/}" )

for release in "${releases[@]}"; do

	pushd "$release" > /dev/null

	variants=( */ )
	variants=( "${variants[@]%/}" )

	for variant in "${variants[@]}"; do

		base=$(head -n1 $variant/Dockerfile | cut -c6-)
		base=${base//*$variant}

		commit="$(dockerfileCommit "$variant")"
		if [[ "$release" == 4 ]]; then
			commit="7ffc74385e243e2dac4d7013a3240c0ae1229f05"
		fi
		fullversion="$(cat "$variant/Dockerfile" | grep -iF "ENV MONICA_VERSION" | sed -E "s@ENV MONICA_VERSION=v([0-9.]+)@\1@")"

		IFS=. read -r major minor patch <<< "${fullversion%%[-+]*}"

		versionAliases=( )
		if [[ "$fullversion" != "$major.$minor.$patch" ]]; then
			versionAliases+=( $fullversion )
		fi
		versionAliases+=( "$major.$minor.$patch" "$major.$minor" "$major" )
		if [[ "$fullversion" = "$latest" ]]; then
			versionAliases+=( "latest" )
		fi

		variantAliases=( "${versionAliases[@]/%/-$variant}" )
		variantAliases=( "${variantAliases[@]//latest-}" )

		if [[ "$fullversion" = "$latest" && "$variant" = "$defaultVariant" ]]; then
			variantAliases+=( "${versionAliases[@]}" )
		fi


		if [[ -n "$base" ]]; then
			# for each variantAliases, preprend a new entry, just before the current one, with the base appended, if the alias ends with the variant
			variantAliases2=( "${variantAliases[@]}" )
			j=0
			for i in "${!variantAliases2[@]}"; do
				if [[ "${variantAliases2[$i]}" == *-"$variant" ]]; then
					variantAliases=( "${variantAliases[@]:0:$j}" "${variantAliases2[$i]}$base" "${variantAliases[@]:$j}" )
					j=$((j+1))
				fi
				j=$((j+1))
			done
		fi

		variantParent="$(awk 'toupper($1) == "FROM" { print $2 }' "$variant/Dockerfile")"
		variantArches="${parentRepoToArches[$variantParent]}"

		cat <<-EOE

			Tags: $(join ', ' "${variantAliases[@]}")
			Architectures: $(join ', ' $variantArches)
			Directory: $release/$variant
			GitCommit: $commit
		EOE
	done

	popd > /dev/null

done