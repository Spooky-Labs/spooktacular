<script lang="ts">
  import { repository } from './release.mjs'
  import { origin, preview } from './link-previews.mjs'
  let { path, title, description }: { path: string; title: string; description: string } = $props()

  const url = $derived(origin + path)
  const docs = $derived(path.startsWith('docs/'))
  const card = $derived(preview(path))
  const image = $derived(origin + 'og/' + card.id + '.png')
  const name = $derived(title.replace(/ (?:· Spooktacular Docs|— Spooktacular)$/, ''))
  const schema = $derived.by(() => {
    const site = {
      '@type': 'WebSite',
      '@id': origin + '#website',
      url: origin,
      name: 'Spooktacular',
    }
    const publisher = {
      '@type': 'Organization',
      name: 'Spooky Labs',
      url: 'https://spookylabs.ai/',
    }
    const graph: Record<string, unknown>[] = [
      {
        '@type': docs && path !== 'docs/' ? 'TechArticle' : 'WebPage',
        name,
        headline: title,
        url,
        description,
        image,
        inLanguage: 'en',
        isPartOf: { '@id': site['@id'] },
        publisher,
      },
    ]
    if (!path) {
      graph.push(
        { ...site, publisher },
        {
          '@type': 'SoftwareApplication',
          name: 'Spooktacular',
          url: origin,
          description,
          image,
          operatingSystem: 'macOS 27 or later on Apple Silicon',
          applicationCategory: 'DeveloperApplication',
          downloadUrl: origin + 'downloads/',
          license: origin + 'license/',
          isAccessibleForFree: true,
          offers: { '@type': 'Offer', price: '0', priceCurrency: 'USD' },
          sameAs: repository,
          publisher,
        },
      )
    } else {
      const trail = [['Spooktacular', origin]]
      if (docs && path !== 'docs/') trail.push(['Documentation', origin + 'docs/'])
      if (
        path.startsWith('docs/documentation/spookcore/') &&
        card.id === 'api' &&
        path !== 'docs/documentation/spookcore/'
      )
        trail.push(['Implementation', origin + 'docs/documentation/spookcore/'])
      trail.push([name, url])
      graph.push({
        '@type': 'BreadcrumbList',
        itemListElement: trail.map(([name, item], i) => ({
          '@type': 'ListItem',
          position: i + 1,
          name,
          item,
        })),
      })
    }
    // Page titles and descriptions may contain markup. Keep it inside JSON.
    return JSON.stringify({ '@context': 'https://schema.org', '@graph': graph }).replaceAll(
      '<',
      '\\u003c',
    )
  })
</script>

<svelte:head>
  <title>{title}</title>
  <meta name="description" content={description} />
  <link rel="canonical" href={url} />
  <meta name="robots" content="max-image-preview:large" />
  <meta property="og:site_name" content="Spooktacular" />
  <meta property="og:type" content={docs && path !== 'docs/' ? 'article' : 'website'} />
  <meta property="og:locale" content="en_US" />
  <meta property="og:title" content={title} />
  <meta property="og:description" content={description} />
  <meta property="og:url" content={url} />
  <meta property="og:image" content={image} />
  <meta property="og:image:type" content="image/png" />
  <meta property="og:image:width" content="1200" />
  <meta property="og:image:height" content="630" />
  <meta property="og:image:alt" content={card.alt} />
  <meta name="twitter:card" content="summary_large_image" />
  <meta name="twitter:title" content={title} />
  <meta name="twitter:description" content={description} />
  <meta name="twitter:image" content={image} />
  <meta name="twitter:image:alt" content={card.alt} />
  {@html '<script type="application/ld+json">' + schema + '</scr' + 'ipt>'}
</svelte:head>
