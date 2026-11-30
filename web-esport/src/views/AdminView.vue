<template>
  <div v-if="auth.role !== 'admin'" class="page">
    <div class="empty-state" style="max-width: 480px; margin: 48px auto;">
      <div>
        <AppIcon name="shield" :size="32" />
      </div>
      <h3>Akses Ditolak (403)</h3>
      <p>
        Halaman Control Center Admin hanya dapat diakses oleh akun dengan role <strong>admin</strong>.
      </p>
      <button class="btn primary" style="margin-top: 16px;" @click="router.push('/')">
        Kembali ke Dashboard Player
      </button>
    </div>
  </div>

  <div v-else class="page admin-page">
    <section class="admin-welcome" id="admin-overview">
      <div>
        <span class="eyebrow">
          <i /> CONTROL CENTER (ROLE: {{ (auth.role || 'USER').toUpperCase() }})
        </span>
        <h2>
          KENDALIKAN <em>ARENA.</em>
        </h2>
        <p>Kelola turnamen resmi, buat bracket pertandingan, dan catat pemenang turnamen.</p>
      </div>
      <div class="admin-actions">
        <button class="btn ghost" @click="modal = 'result'">
          <AppIcon name="crown" /> Catat Hasil Match
        </button>
        <button class="btn ghost" @click="modal = 'match'">
          <AppIcon name="swords" /> Buat Pertandingan
        </button>
        <button class="btn primary" @click="modal = 'tournament'">
          <AppIcon name="plus" /> Buat Turnamen
        </button>
      </div>
    </section>

    <section class="stats-grid admin-stats">
      <article
        v-for="(item, i) in stats"
        :key="item.label"
        class="stat-card"
      >
        <div :class="`stat-icon c${i}`">
          <AppIcon :name="item.icon" />
        </div>
        <span>{{ item.label }}</span>
        <strong>{{ item.value }}</strong>
        <small>{{ item.meta }}</small>
      </article>
    </section>

    <section style="margin-top: 20px;">
      <SectionTitle kicker="MANAGEMENT" title="Daftar Turnamen" />
      <div v-if="tournaments.length > 0" class="table-card">
        <div class="table-head">
          <span>TURNAMEN</span>
          <span>KUOTA &amp; TERISI</span>
          <span>STATUS</span>
          <span>AKSI ADMIN</span>
        </div>
        <div
          v-for="t in tournaments"
          :key="t.id"
          class="table-row"
        >
          <div>
            <img
              v-if="t.poster_image"
              class="game-logo poster-thumb"
              :src="t.poster_image"
              alt=""
            />
            <span v-else class="game-logo">
              {{ (t.name.trim().slice(0, 1) || '?').toUpperCase() }}
            </span>
            <p>
              <strong>{{ t.name }}</strong>
              <small>ID #{{ t.id }}</small>
            </p>
          </div>
          <span>
            {{ t.total_slots - t.available_slots }} / {{ t.total_slots }} TIM
          </span>
          <StatusBadge :tone="t.status === 'open' ? 'green' : 'purple'">
            {{ t.status || 'open' }}
          </StatusBadge>
          <div class="table-actions">
            <button
              class="danger-icon"
              :aria-label="`Hapus ${t.name}`"
              title="Hapus Turnamen (Khusus Admin)"
              @click="handleDeleteTournament(t.name)"
            >
              <AppIcon name="trash" :size="17" />
            </button>
          </div>
        </div>
      </div>
      <div v-else class="empty-state">
        <div>
          <AppIcon name="trophy" :size="30" />
        </div>
        <h3>Belum ada turnamen terdaftar</h3>
        <p>Gunakan tombol "Buat Turnamen" di atas untuk menambahkan turnamen baru.</p>
      </div>
    </section>

    <!-- MODAL CREATE TOURNAMENT -->
    <ModalDialog v-if="modal === 'tournament'" title="Buat Turnamen Baru" @close="closeTournamentModal">
      <form @submit.prevent="handleCreateTournament">
        <label class="field-label">NAMA TURNAMEN</label>
        <input
          v-model="newTourneyName"
          class="input"
          required
          placeholder="Contoh: VALORANT MASTERS 2026"
        />
        <label class="field-label">KUOTA MAKSIMAL TIM</label>
        <input
          v-model.number="newTourneySlots"
          class="input"
          type="number"
          min="2"
          max="64"
          required
        />
        <label class="field-label" for="tournament-poster">POSTER TURNAMEN (OPSIONAL)</label>
        <div class="poster-picker">
          <small class="poster-help" id="tournament-poster-help">PNG, JPG, atau WEBP; maksimal 1,5 MB setelah diproses.</small>
          <img v-if="newTourneyPoster" :src="newTourneyPoster" alt="Pratinjau poster turnamen" />
          <div v-else class="poster-picker-empty">
            <AppIcon name="plus" :size="22" />
            <span>Belum ada poster</span>
          </div>
          <div class="poster-picker-actions">
            <label class="btn ghost poster-file-btn" :class="{ disabled: posterProcessing }">
              {{ posterProcessing ? 'Memproses...' : newTourneyPoster ? 'Ganti Gambar' : 'Pilih Gambar' }}
              <input
                id="tournament-poster"
                type="file"
                accept="image/png,image/jpeg,image/webp"
                aria-describedby="tournament-poster-help"
                :disabled="posterProcessing"
                @change="handlePosterFile"
              />
            </label>
            <button
              v-if="newTourneyPoster || posterError"
              type="button"
              class="danger-icon"
              title="Hapus poster"
              aria-label="Hapus poster"
              @click="clearPoster"
            >
              <AppIcon name="trash" :size="16" />
            </button>
          </div>
          <small v-if="posterError" class="poster-error">{{ posterError }}</small>
        </div>
        <button
          class="btn primary full"
          type="submit"
          :disabled="loading || posterProcessing"
          style="margin-top: 16px;"
        >
          {{ loading ? 'Menyimpan...' : 'Buat Turnamen Baru' }} <AppIcon name="arrow" />
        </button>
      </form>
    </ModalDialog>

    <!-- MODAL CREATE MATCH -->
    <ModalDialog v-if="modal === 'match'" title="Buat Pertandingan Baru" @close="modal = null">
      <form @submit.prevent="handleCreateMatch">
        <label class="field-label">PILIH TURNAMEN</label>
        <select v-model="matchTourney" class="input">
          <option v-for="t in tournaments" :key="t.id" :value="t.name">
            {{ t.name }}
          </option>
        </select>
        <label class="field-label">TIM 1</label>
        <select v-model="matchTeam1" class="input" required>
          <option value="">-- Pilih Tim 1 --</option>
          <option v-for="t in teams" :key="t.id" :value="t.name">
            {{ t.name }}
          </option>
        </select>
        <label class="field-label">TIM 2</label>
        <select v-model="matchTeam2" class="input" required>
          <option value="">-- Pilih Tim 2 --</option>
          <option v-for="t in teams" :key="t.id" :value="t.name">
            {{ t.name }}
          </option>
        </select>
        <label class="field-label">NOMOR RONDE</label>
        <input
          v-model.number="matchRound"
          class="input"
          type="number"
          min="1"
          max="10"
        />
        <button
          class="btn primary full"
          type="submit"
          :disabled="loading"
          style="margin-top: 16px;"
        >
          {{ loading ? 'Menyimpan...' : 'Simpan Pertandingan' }} <AppIcon name="calendar" />
        </button>
      </form>
    </ModalDialog>

    <!-- MODAL SET RESULT -->
    <ModalDialog v-if="modal === 'result'" title="Catat Pemenang Pertandingan" @close="modal = null">
      <form @submit.prevent="handleSetMatchResult">
        <label class="field-label">TURNAMEN</label>
        <select v-model="resTourney" class="input">
          <option v-for="t in tournaments" :key="t.id" :value="t.name">
            {{ t.name }}
          </option>
        </select>
        <label class="field-label">SALAH SATU TIM YANG BERTANDING</label>
        <select v-model="resTeam" class="input" required>
          <option value="">-- Pilih Tim --</option>
          <option v-for="t in teams" :key="t.id" :value="t.name">
            {{ t.name }}
          </option>
        </select>
        <label class="field-label">TIM PEMENANG</label>
        <select v-model="resWinner" class="input" required>
          <option value="">-- Pilih Tim Pemenang --</option>
          <option v-for="t in teams" :key="t.id" :value="t.name">
            {{ t.name }}
          </option>
        </select>
        <button
          class="btn primary full"
          type="submit"
          :disabled="loading"
          style="margin-top: 16px;"
        >
          {{ loading ? 'Menyimpan...' : 'Kukuhkan Pemenang Match' }} <AppIcon name="check" />
        </button>
      </form>
    </ModalDialog>
  </div>
</template>

<script setup lang="ts">
import { ref, computed, onMounted } from 'vue'
import { useRouter } from 'vue-router'
import { api, getStoredAuth, ApiTournament, ApiTeamSummary } from '../api'
import AppIcon, { IconName } from '../components/AppIcon.vue'
import SectionTitle from '../components/SectionTitle.vue'
import StatusBadge from '../components/StatusBadge.vue'
import ModalDialog from '../components/ModalDialog.vue'

const emit = defineEmits<{
  (e: 'toast', msg: string): void
}>()

const router = useRouter()
const tournaments = ref<ApiTournament[]>([])
const teams = ref<ApiTeamSummary[]>([])
const modal = ref<'tournament' | 'match' | 'result' | null>(null)
const newTourneyName = ref('')
const newTourneySlots = ref(16)
const newTourneyPoster = ref<string | null>(null)
const posterError = ref('')
const posterProcessing = ref(false)
let posterRequest = 0

const matchTourney = ref('')
const matchTeam1 = ref('')
const matchTeam2 = ref('')
const matchRound = ref(1)

const resTourney = ref('')
const resTeam = ref('')
const resWinner = ref('')

const loading = ref(false)
const auth = ref(getStoredAuth())
const apiOnline = ref<boolean | null>(null)
const apiHost = typeof window !== 'undefined' && window.location.host ? window.location.host : 'same-origin'

const stats = computed<{ label: string; value: string; meta: string; icon: IconName }[]>(() => [
  { label: 'Turnamen Aktif', value: String(tournaments.value.length), meta: 'Di seluruh kompetisi', icon: 'trophy' },
  { label: 'Tim Terdaftar', value: String(teams.value.length), meta: 'Skuad aktif di liga', icon: 'users' },
  { label: 'Akses Admin', value: auth.value.role === 'admin' ? 'AKTIF' : 'NON-ADMIN', meta: auth.value.username || 'Anonymous', icon: 'shield' },
  { label: 'Status Server', value: apiOnline.value === false ? 'OFFLINE' : 'ONLINE', meta: apiHost, icon: 'bolt' },
])

const loadData = async () => {
  const healthRes = await api.checkHealth()
  apiOnline.value = healthRes.ok
  const tourneyRes = await api.getTournaments()
  if (tourneyRes.ok && tourneyRes.data) {
    tournaments.value = tourneyRes.data
    if (tourneyRes.data.length > 0 && !matchTourney.value) {
      matchTourney.value = tourneyRes.data[0].name
      resTourney.value = tourneyRes.data[0].name
    }
  }
  const teamsRes = await api.getTeams()
  if (teamsRes.ok && teamsRes.data) teams.value = teamsRes.data
}

onMounted(() => {
  auth.value = getStoredAuth()
  loadData()
})

const compressPoster = (file: File, maxDimension = 1600, quality = 0.82) =>
  new Promise<string>((resolve, reject) => {
    const img = new Image()
    const url = URL.createObjectURL(file)
    img.onload = () => {
      const scale = Math.min(1, maxDimension / img.width, maxDimension / img.height)
      const canvas = document.createElement('canvas')
      canvas.width = Math.max(1, Math.round(img.width * scale))
      canvas.height = Math.max(1, Math.round(img.height * scale))
      const ctx = canvas.getContext('2d')
      URL.revokeObjectURL(url)
      if (!ctx) {
        reject(new Error('Canvas tidak didukung browser ini'))
        return
      }
      ctx.drawImage(img, 0, 0, canvas.width, canvas.height)
      const poster = canvas.toDataURL('image/jpeg', quality)
      if (poster.length > 1_500_000) {
        reject(new Error('Poster terlalu besar setelah diproses.'))
        return
      }
      resolve(poster)
    }
    img.onerror = () => {
      URL.revokeObjectURL(url)
      reject(new Error('Gagal membaca gambar'))
    }
    img.src = url
  })

const handlePosterFile = async (event: Event) => {
  const input = event.target as HTMLInputElement
  const file = input.files?.[0]
  input.value = ''
  posterError.value = ''
  if (!file) return
  if (!['image/png', 'image/jpeg', 'image/webp'].includes(file.type)) {
    posterError.value = 'Format poster harus PNG, JPG, atau WEBP.'
    return
  }
  if (file.size > 8 * 1024 * 1024) {
    posterError.value = 'Ukuran gambar maksimal 8 MB.'
    return
  }
  const request = ++posterRequest
  posterProcessing.value = true
  try {
    const poster = await compressPoster(file)
    if (request === posterRequest && modal.value === 'tournament') newTourneyPoster.value = poster
  } catch (error: any) {
    if (request === posterRequest && modal.value === 'tournament') {
      posterError.value = error?.message || 'Gagal memproses gambar.'
    }
  } finally {
    if (request === posterRequest) posterProcessing.value = false
  }
}

const clearPoster = () => {
  posterRequest++
  posterProcessing.value = false
  newTourneyPoster.value = null
  posterError.value = ''
}

const closeTournamentModal = () => {
  modal.value = null
  clearPoster()
}

const handleCreateTournament = async () => {
  if (loading.value || posterProcessing.value) return
  if (posterError.value) {
    emit('toast', posterError.value)
    return
  }
  loading.value = true
  const res = await api.createTournament(
    newTourneyName.value,
    newTourneySlots.value,
    newTourneyPoster.value
  )
  loading.value = false
  if (res.ok) {
    emit('toast', `Turnamen "${newTourneyName.value}" berhasil dibuat!`)
    modal.value = null
    newTourneyName.value = ''
    clearPoster()
    loadData()
  } else {
    emit('toast', res.message || "Gagal membuat turnamen (Pastikan Anda login sebagai role 'admin')")
  }
}

const handleDeleteTournament = async (name: string) => {
  if (!confirm(`Hapus turnamen "${name}"?`)) return
  const res = await api.deleteTournament(name)
  if (res.ok) {
    emit('toast', `Turnamen "${name}" berhasil dihapus.`)
    loadData()
  } else {
    emit('toast', res.message || 'Gagal menghapus turnamen (hanya admin)')
  }
}

const handleCreateMatch = async () => {
  if (matchTeam1.value === matchTeam2.value) {
    emit('toast', 'Tim 1 dan Tim 2 tidak boleh sama!')
    return
  }
  loading.value = true
  const res = await api.createMatch(matchTourney.value, matchTeam1.value, matchTeam2.value, matchRound.value)
  loading.value = false
  if (res.ok) {
    emit('toast', 'Pertandingan berhasil dibuat dan masuk jadwal!')
    modal.value = null
  } else {
    emit('toast', res.message || 'Gagal membuat match (hanya admin)')
  }
}

const handleSetMatchResult = async () => {
  loading.value = true
  const res = await api.setMatchResult(resTourney.value, resTeam.value, resWinner.value)
  loading.value = false
  if (res.ok) {
    emit('toast', `Hasil match turnamen ${resTourney.value} dicatat! Pemenang: ${resWinner.value}`)
    modal.value = null
  } else {
    emit('toast', res.message || 'Gagal mencatat pemenang (hanya admin)')
  }
}
</script>
