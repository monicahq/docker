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

if [ -n "${1:-}" ]; then
	releases=( "$1" )
fi
if [ -n "${2:-}" ]; then
	variants=( "$2" )
fi

for release in ${releases[@]}; do
	for variant in ${variants[@]}; do
	    base=$(head -n1 $release/$variant/Dockerfile | cut -c6-)
		docker pull $base
		docker buildx build --cache-from monica:$release-$variant -t monica:$release-$variant $release/$variant
	done
done

docker images
