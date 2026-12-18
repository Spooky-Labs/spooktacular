<script lang="ts">
  let { company = false }: { company?: boolean } = $props()
  const id = $derived(company ? 'spooky-labs' : 'spooktacular')
</script>

<div
  class="brand flex items-center whitespace-nowrap font-semibold text-black dark:text-white"
  class:company
>
  <img
    class="shrink-0 dark:invert"
    src={import.meta.env.BASE_URL + 'press-kit/' + id + '-mark-black.svg'}
    alt=""
  />
  <span>{company ? 'Spooky Labs' : 'Spooktacular'}</span>
</div>

<style>
  /* Both pieces scale from the width available to their link. */
  .brand {
    font-size: 14cqi;
    letter-spacing: -0.0425em;
    line-height: 1;
    gap: 0.24em;
  }
  .brand.company {
    font-size: 14.8cqi;
    gap: 0.1em;
  }
  /* Center the marks on the capitals. The company ghost has one transparent
     row at each edge of its 32px grid. */
  img {
    width: 0.76em;
    height: 0.76em;
  }
  .company img {
    width: 0.81em;
    height: 0.81em;
  }
  @supports (text-box: trim-both cap alphabetic) {
    span {
      text-box: trim-both cap alphabetic;
      padding-bottom: 0.02em;
    }
  }
</style>
