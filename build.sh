#!/bin/bash
set -ex

releases=(
    6
)

variants=(
    apache
    fpm
    fpm-alpine
)

declare -A php_version=(
    [default]='8.5'
)

nocache="--no-cache"
if [ -n "${1:-}" ]; then
	releases=( "$1" )
fi
if [ -n "${2:-}" ]; then
	variants=( "$2" )
	nocache=""
fi

for release in ${releases[@]}; do
	for variant in ${variants[@]}; do
	    php=${php_version[$release]-${php_version[default]}}
		docker pull php:$php-$variant
		docker buildx build $nocache -t monica:$release-$variant $release/$variant
	done
done

docker images
