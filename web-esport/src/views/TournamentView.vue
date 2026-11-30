<template>
  <transition name="page-view" mode="out-in">
  <!-- DETAIL VIEW -->
  <div v-if="selectedTournament" :key="`tourney-${selectedTournament.id}`" class="page">
    <button class="back-to-catalog" @click="selectedTournament = null">
      <AppIcon name="arrow" :size="17" /> Kembali ke Semua Turnamen
    </button>
    <section class="tournament-hero">
      <img v-if="selectedTournament.poster_image" :src="selectedTournament.poster_image" alt="" />
      <div v-else class="poster-fallback hero-fallback">
        <span>{{ initialOf(selectedTournament.name) }}</span>
      </div>
      <div class="hero-shade" />
      <div class="tournament-hero-copy">
        <StatusBadge tone="green">{{ selectedTournament.status || 'open' }}</StatusBadge>
        <span class="event-code">AC / EVENT #{{ selectedTournament.id }}</span>
        <h2>{{ selectedTournament.name }}</h2>
        <p>
          Turnamen kompetitif resmi musim ini. Daftarkan tim terbaikmu sekarang dan rebut gelar juara di bracket utama.
        </p>
        <div class="event-meta">
          <span>
            <AppIcon name="trophy" /> {{ selectedTournament.total_slots }} Kuota Tim
          </span>
          <span>
            <AppIcon name="users" /> {{ selectedTournament.available_slots }} Slot Tersedia
          </span>
          <span>
            <AppIcon name="gamepad" /> 5v5 • Single Elimination
          </span>
        </div>
      </div>
    </section>

    <div class="tournament-layout">
      <section>
        <SectionTitle kicker="OVERVIEW" title="Tentang &amp; Regulasi Turnamen" />
        <div class="content-card prose markdown-body" style="margin-bottom: 18px;">
          <p>
            <strong>{{ selectedTournament.name }}</strong> mempertemukan <code>{{ selectedTournament.total_slots }} TIM</code> terbaik dalam format eliminasi langsung (<em>Single Elimination</em>). Setiap tim wajib memiliki kapten aktif untuk melakukan registrasi ke dalam bracket pertandingan.
          </p>
          <blockquote>
            <p>
              <strong>Catatan Kompetisi:</strong> Pastikan seluruh anggota roster telah bergabung di halaman <code>Tim Saya</code> sebelum kapten mengunci pendaftaran turnamen.
            </p>
          </blockquote>
          <h3>Format Kompetisi</h3>
          <div class="format-grid">
            <div>
              <b>01</b>
              <strong>REGISTRASI</strong>
              <span>KUOTA {{ selectedTournament.total_slots }} TIM</span>
            </div>
            <div>
              <b>02</b>
              <strong>BRACKET</strong>
              <span>SINGLE ELIMINATION</span>
            </div>
            <div>
              <b>03</b>
              <strong>GRAND FINAL</strong>
              <span>PENENTUAN JUARA</span>
            </div>
          </div>
          <h3>Peraturan &amp; Ketentuan Roster</h3>
          <ul>
            <li>Setiap skuad terdiri dari maksimal <strong>5 pemain aktif</strong> di dalam satu roster resmi.</li>
            <li>Hanya <code>Team Captain</code> yang memiliki otorisasi untuk mendaftarkan tim ke turnamen.</li>
            <li>Tim wajib hadir di lobby pertandingan minimal <code>15 menit</code> sebelum jadwal match dimulai.</li>
          </ul>
          <h3>Tahapan Bracket</h3>
          <table>
            <thead>
              <tr>
                <th>Tahap</th>
                <th>Format Match</th>
                <th>Keterangan</th>
              </tr>
            </thead>
            <tbody>
              <tr>
                <td><strong>Babak Kualifikasi</strong></td>
                <td><code>Best of 1 (BO1)</code></td>
                <td>Eliminasi langsung hingga semifinal</td>
              </tr>
              <tr>
                <td><strong>Semifinal</strong></td>
                <td><code>Best of 3 (BO3)</code></td>
                <td>Perebutan tiket menuju babak puncak</td>
              </tr>
              <tr>
                <td><strong>Grand Final</strong></td>
                <td><code>Best of 5 (BO5)</code></td>
                <td>Penentuan juara utama turnamen</td>
              </tr>
            </tbody>
          </table>
        </div>

        <SectionTitle kicker="PARTICIPANTS" :title="`Tim Terdaftar (${registeredTeams.length})`" />
        <div v-if="registeredTeams.length > 0" class="roster-list" style="margin-top: 14px;">
          <article
            v-for="(team, idx) in registeredTeams"
            :key="team.team_id"
            class="roster-row"
          >
            <div :class="`avatar large av${idx % 4}`">
              {{ team.team_name.slice(0, 2).toUpperCase() }}
            </div>
            <div class="member-name">
              <strong>{{ team.team_name }}</strong>
              <small>Kapten: {{ team.captain_username }}</small>
            </div>
            <div class="member-role">
              <span>TERDAFTAR</span>
              <strong>{{ team.registered_at.slice(0, 10) }}</strong>
            </div>
            <StatusBadge tone="green">Terverifikasi</StatusBadge>
          </article>
        </div>
        <div v-else class="empty-state" style="min-height: 200px; margin-top: 14px;">
          <div>
            <AppIcon name="users" :size="28" />
          </div>
          <h3>Belum ada tim peserta</h3>
          <p>Jadilah tim pertama yang mendaftar ke turnamen ini melalui kartu pendaftaran di samping.</p>
        </div>
      </section>

      <aside>
        <div class="register-card">
          <span class="eyebrow">
            <i /> PENDAFTARAN TIM
          </span>
          <div class="slot-count">
            <strong>{{ filledSlots }}</strong>
            <span>
              / {{ selectedTournament.total_slots }}
              <br />
              TIM TERDAFTAR
            </span>
          </div>
          <div class="progress thick">
            <i :style="{ width: `${capacityPercentage}%` }" />
          </div>
          <div class="capacity-label">
            <span>Slot Terisi</span>
            <b>{{ capacityPercentage }}%</b>
          </div>
          <hr />

          <template v-if="myTeams.length > 0">
            <label class="field-label">PILIH TIM ANDA (SEBAGAI KAPTEN)</label>
            <select
              v-model="selectedTeamToRegister"
              class="input"
              style="margin-bottom: 16px;"
            >
              <option value="">-- Pilih Tim --</option>
              <option v-for="t in myTeams" :key="t.id" :value="t.name">
                {{ t.name }}
              </option>
            </select>
            <button
              class="btn primary full"
              :disabled="!selectedTeamToRegister || loading || selectedTournament.available_slots <= 0"
              @click="handleRegisterTeam(selectedTournament.name, selectedTeamToRegister)"
            >
              {{ loading ? 'Mendaftarkan...' : 'Daftarkan Tim Ini' }} <AppIcon name="arrow" />
            </button>
          </template>
          <p v-else style="font-size: 12px; color: var(--muted); margin-bottom: 14px;">
            {{ auth.username
              ? "Anda belum memimpin tim apapun. Buat tim terlebih dahulu di menu 'Tim Saya'."
              : "Silakan login untuk mendaftarkan tim Anda." }}
          </p>

          <button
            class="btn ghost full"
            style="margin-top: 10px;"
            @click="router.push('/schedule')"
          >
            Lihat Jadwal Pertandingan
          </button>
        </div>

        <div class="organizer">
          <div class="organizer-logo">AC</div>
          <div>
            <span>PENYELENGGARA</span>
            <strong>ARENA CORE OFFICIAL</strong>
            <small>
              <AppIcon name="check" :size="13" /> Terverifikasi
            </small>
          </div>
        </div>
      </aside>
    </div>
  </div>

  <!-- BROWSER VIEW -->
  <div v-else key="tourney-browser" class="page tournament-browser">
    <section class="tournament-browser-head">
      <div>
        <span class="eyebrow">
          <i /> COMPETE &amp; GROW
        </span>
        <h2>
          TEMUKAN TURNAMEN <em>BERIKUTNYA.</em>
        </h2>
        <p>
          Semua turnamen aktif tersedia di sini. Pilih turnamen untuk melihat detail format kompetisi dan mendaftarkan timmu.
        </p>
      </div>
      <div class="browser-total">
        <strong>{{ tournaments.length }}</strong>
        <span>TURNAMEN TERSEDIA</span>
      </div>
    </section>

    <div class="tournament-browser-tools">
      <label class="tournament-search">
        <AppIcon name="search" :size="18" />
        <input
          v-model="searchTournament"
          aria-label="Cari turnamen"
          placeholder="Cari nama turnamen..."
        />
        <button
          v-if="searchTournament"
          aria-label="Hapus pencarian"
          @click="searchTournament = ''"
        >
          <AppIcon name="close" :size="16" />
        </button>
      </label>
    </div>

    <div class="browser-result-head">
      <div>
        <span>TURNAMEN</span>
        <strong>Semua Kompetisi Aktif</strong>
      </div>
      <span>{{ visibleTournaments.length }} HASIL</span>
    </div>

    <div v-if="visibleTournaments.length > 0" class="tournament-catalog">
      <button
        v-for="tournament in visibleTournaments"
        :key="tournament.id"
        class="catalog-card"
        @click="selectedTournament = tournament"
      >
        <div class="catalog-cover">
          <img v-if="tournament.poster_image" :src="tournament.poster_image" alt="" />
          <div v-else class="poster-fallback">
            <span>{{ initialOf(tournament.name) }}</span>
          </div>
          <div class="cover-shade" />
          <StatusBadge
            :tone="
              tournament.status === 'open'
                ? 'green'
                : tournament.status === 'completed'
                  ? 'blue'
                  : 'purple'
            "
          >
            {{ tournament.status || 'open' }}
          </StatusBadge>
          <span class="catalog-date">ID #{{ tournament.id }}</span>
        </div>
        <div class="catalog-body">
          <span>E-SPORT TOURNAMENT</span>
          <h3>{{ tournament.name }}</h3>
          <p>Single Elimination • Competitive Bracket</p>
          <div class="catalog-meta">
            <div>
              <small>STATUS</small>
              <strong>{{ tournament.status?.toUpperCase() || 'OPEN' }}</strong>
            </div>
            <span>
              {{ tournament.total_slots - tournament.available_slots }}/{{ tournament.total_slots }} TIM
            </span>
          </div>
          <div class="progress">
            <i :style="{ width: `${slotPercentage(tournament)}%` }" />
          </div>
          <span class="catalog-link">
            Lihat Peserta &amp; Daftar <AppIcon name="arrow" :size="16" />
          </span>
        </div>
      </button>
    </div>

    <div v-else class="empty-state">
      <div>
        <AppIcon name="search" :size="30" />
      </div>
      <h3>Turnamen tidak ditemukan</h3>
      <p>Belum ada turnamen yang sesuai dengan kata kunci pencarianmu.</p>
    </div>
  </div>
  </transition>
</template>

<script setup lang="ts">
import { ref, computed, watch, onMounted } from 'vue'
import { useRouter } from 'vue-router'
import { api, getStoredAuth, ApiTournament, ApiTournamentTeam, ApiTeamSummary } from '../api'
import AppIcon from '../components/AppIcon.vue'
import SectionTitle from '../components/SectionTitle.vue'
import StatusBadge from '../components/StatusBadge.vue'

const emit = defineEmits<{
  (e: 'toast', msg: string): void
}>()

const router = useRouter()
const tournaments = ref<ApiTournament[]>([])
const selectedTournament = ref<ApiTournament | null>(null)
const registeredTeams = ref<ApiTournamentTeam[]>([])
const myTeams = ref<ApiTeamSummary[]>([])
const selectedTeamToRegister = ref('')
const searchTournament = ref('')
const loading = ref(false)
const auth = ref(getStoredAuth())

const initialOf = (name: string) => (name.trim().slice(0, 1) || '?').toUpperCase()

const slotPercentage = (tournament: ApiTournament) => {
  if (tournament.total_slots <= 0) return 0
  const filled = tournament.total_slots - tournament.available_slots
  return Math.round((filled / tournament.total_slots) * 100)
}

const filledSlots = computed(() => {
  if (!selectedTournament.value) return 0
  return selectedTournament.value.total_slots - selectedTournament.value.available_slots
})

const capacityPercentage = computed(() => {
  if (!selectedTournament.value) return 0
  return slotPercentage(selectedTournament.value)
})

const visibleTournaments = computed(() =>
  tournaments.value.filter((t) =>
    t.name.toLowerCase().includes(searchTournament.value.toLowerCase())
  )
)

const loadTournaments = async () => {
  const res = await api.getTournaments()
  if (res.ok && res.data) tournaments.value = res.data
}

watch(selectedTournament, async (newVal) => {
  if (newVal) {
    const res = await api.getTournamentTeams(newVal.name)
    if (res.ok && res.data) registeredTeams.value = res.data
  } else {
    registeredTeams.value = []
  }
})

onMounted(async () => {
  auth.value = getStoredAuth()
  await loadTournaments()
  const teamsRes = await api.getTeams()
  if (teamsRes.ok && teamsRes.data) {
    myTeams.value = teamsRes.data.filter((t) => t.captain_username === auth.value.username)
  }
})

const handleRegisterTeam = async (tournamentName: string, teamName: string) => {
  if (!auth.value.username) {
    emit('toast', 'Silakan login sebagai kapten tim untuk mendaftar.')
    return
  }
  if (!teamName) {
    emit('toast', 'Pilih tim Anda terlebih dahulu.')
    return
  }
  loading.value = true
  const res = await api.registerTournament(tournamentName, teamName)
  loading.value = false
  if (res.ok) {
    emit('toast', `Tim ${teamName} berhasil didaftarkan ke ${tournamentName}!`)
    const r = await api.getTournamentTeams(tournamentName)
    if (r.ok && r.data) registeredTeams.value = r.data
    await loadTournaments()
    if (selectedTournament.value) {
      const updated = tournaments.value.find((t) => t.name === selectedTournament.value?.name)
      if (updated) selectedTournament.value = updated
    }
  } else {
    emit('toast', res.message || 'Gagal mendaftarkan tim ke turnamen')
  }
}
</script>
