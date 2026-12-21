<script lang="ts">
  import { RotateCcw } from '@lucide/svelte'
  import Scene from './Scene.svelte'
  let { name, title, files = 'both' }: { name: string; title: string; files?: string } = $props()
</script>

<div class="study">
  <Scene {name} {files} label={title} />
  <button
    type="button"
    aria-label={'Replay animation for ' + title}
    title="Replay animation"
    class="replay-scene"
  >
    <RotateCcw size={15} />
  </button>
</div>
