#!/bin/bash
set -e

IFS='
'

echo Initialisation

_template() {
    sed -e 's/\\/\\\\/g' $1 | sed -E ':a;N;$!ba;s/\r{0,1}\n/%0A/g'
}

_packagistVersion() {
    package=$1
    withRC=$2
    withRC=${withRC:-false}
    if [[ "$withRC" == "true" ]]; then
        version=$(curl -fsSL "https://repo.packagist.org/p2/$package.json" | jq -r ".packages.[\"$package\"] | .[0].version")
    else
        version=$(curl -fsSL "https://repo.packagist.org/p2/$package.json" | jq -r ".packages.[\"$package\"] | map(select(.version | contains(\"RC\") | not)) | .[0].version")
    fi
    # remove any leading "v" from the version string
    version="${version#v}"
    echo "$version"
}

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
    [6]='8.5'
)

declare -A cmd=(
    [apache]='apache2-foreground'
    [fpm]='php-fpm'
    [fpm-alpine]='php-fpm'
)

declare -A base=(
    [apache]='debian'
    [fpm]='debian'
    [fpm-alpine]='alpine'
)

declare -A baseVersion=(
    [debian]='-trixie'
    [alpine]='3.25'
)

declare -A document=(
    [apache]=$(_template .templates/Dockerfile-apache.template)
    [fpm]=''
    [fpm-alpine]=''
)

declare -A pieVersions=(
    [apcu]=$(_packagistVersion apcu/apcu)
    [igbinary]=$(_packagistVersion igbinary/igbinary true)
    [memcached]=$(_packagistVersion php-memcached/php-memcached)
    [redis]=$(_packagistVersion phpredis/phpredis)
)

label=$(_template .templates/Dockerfile-label.template)

pieVersion=$(gh api repos/php/pie/releases/latest --jq '.tag_name')
pieDigest=$(gh api repos/php/pie/releases/latest --jq '.assets | map(select(.name=="pie.phar")) | .[0].digest')
pieDigest="${pieDigest#sha256:}"

echo "  pie version: $pieVersion"
echo "  Apcu version: ${pieVersions[apcu]}"
echo "  Igbinary version: ${pieVersions[igbinary]}"
echo "  Memcached version: ${pieVersions[memcached]}"
echo "  Redis version: ${pieVersions[redis]}"

head=$(_template .templates/Dockerfile-head.template)
extra=$(_template .templates/Dockerfile-extra.template)
install=$(_template .templates/Dockerfile-install.template)

if [[ -n "${1:-}" ]]; then
    releases=( "$1" )
fi
if [[ -n "${2:-}" ]]; then
    variants=( "$2" )
fi

for release in "${releases[@]}"; do

    echo "Processing release $release"

    version="$(gh api repos/monicahq/monica/releases --jq 'map(select(.tag_name | startswith ("v'$release'"))) | .[0].tag_name')"
    echo "  Monica version: $version"
    commit="$(gh api repos/monicahq/monica/tags --jq 'map(select(.name | contains ("'$version'"))) | .[].commit.sha')"
    echo "  Commit: $commit"

    foot=$(_template .templates/Dockerfile-foot$release.template)

    for variant in "${variants[@]}"; do
        echo Generating $variant variant...
        rm -rf $release/$variant
        mkdir -p $release/$variant
        phpVersion=${php_version[$release]-${php_version[default]}}

        template=".templates/Dockerfile-${base[$variant]}.template"
        baseVersion="${baseVersion[${base[$variant]}]}"

        sed -e '
            s@%%HEAD%%@'"$head"'@;
            s@%%FOOT%%@'"$foot"'@;
            s@%%EXTRA_INSTALL%%@'"$extra"'@;
            s@%%INSTALL%%@'"$install"'@;
            s/%%VARIANT%%/'"$variant$baseVersion"'/;
            s/%%PHP_VERSION%%/'"$phpVersion"'/;
            s#%%LABEL%%#'"$label"'#;
            s/%%VERSION%%/'"$version"'/g;
            s/%%COMMIT%%/'"$commit"'/;
            s/%%CMD%%/'"${cmd[$variant]}"'/;
            s@%%APACHE_DOCUMENT%%@'"${document[$variant]}"'@;
            s/%%APCU_VERSION%%/'"${pieVersions[apcu]}"'/;
            s/%%IGBINARY_VERSION%%/'"${pieVersions[igbinary]}"'/;
            s/%%MEMCACHED_VERSION%%/'"${pieVersions[memcached]}"'/;
            s/%%REDIS_VERSION%%/'"${pieVersions[redis]}"'/;
            s/%%PIE_VERSION%%/'"$pieVersion"'/;
            s/%%PIE_DIGEST%%/'"$pieDigest"'/;
        ' \
            -e "s/%0A/\n/g;" \
            $template > "$release/$variant/Dockerfile"
        
        cp .templates/scripts/$release/* $release/$variant/
    done
done
