<script lang="ts">
  import { RotateCcw } from '@lucide/svelte'
  import Scene from './Scene.svelte'
  let { name, title }: { name: string; title: string } = $props()
</script>

<div class="study">
  <Scene {name} />
  <button
    type="button"
    aria-label={'Replay animation for ' + title}
    title="Replay animation"
    class="replay-scene"
  >
    <RotateCcw size={15} />
  </button>
</div>
