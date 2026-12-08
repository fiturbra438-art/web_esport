<template>
  <transition name="page-view" mode="out-in">
  <!-- DETAIL VIEW -->
  <div v-if="selectedTournament" :key="`tourney-${selectedTournament.id}`" class="page">
    <button class="back-to-catalog" @click="selectedTournament = null">
      <AppIcon name="arrow" :size="17" /> Kembali ke Semua Turnamen
    </button>
    <div class="page-sticky-header">
      <section class="tournament-hero">
      <img v-if="selectedTournament.poster_image" :src="selectedTournament.poster_image" alt="" />
      <div v-else class="poster-fallback hero-fallback">
        <span>{{ initialOf(selectedTournament.name) }}</span>
      </div>
      <div class="hero-shade" />
      <div class="tournament-hero-copy">
        <div class="hero-badges-row">
          <StatusBadge tone="green">{{ selectedTournament.status || 'open' }}</StatusBadge>
          <span :class="['mode-chip', selectedTournament.match_format]">
            {{ formatTournamentMode(selectedTournament) }}
          </span>
        </div>
        <span class="event-code">AC / EVENT #{{ selectedTournament.id }}</span>
        <h2>{{ selectedTournament.name }}</h2>
        <p v-if="selectedTournament.description" class="hero-custom-desc">
          {{ selectedTournament.description }}
        </p>
        <p v-else-if="selectedTournament.match_format === 'battle_royale'">
          Kompetisi Battle Royale resmi dengan sistem poin placement &amp; eliminasi (kill). Kumpulkan poin tertinggi di setiap lobby untuk memuncaki klasemen!
        </p>
        <p v-else-if="selectedTournament.match_format === 'single_player'">
          Turnamen Single Player 1v1 resmi. Daftar langsung secara solo tanpa perlu membuat tim dan buktikan skill individumu di bracket utama.
        </p>
        <p v-else>
          Turnamen kompetitif resmi musim ini. Daftarkan tim terbaikmu sekarang dan rebut gelar juara di bracket utama.
        </p>
        <div class="event-meta">
          <span>
            <AppIcon name="trophy" /> {{ selectedTournament.total_slots }} Kuota {{ participantUnit(selectedTournament) }}
          </span>
          <span>
            <AppIcon name="users" /> {{ selectedTournament.available_slots }} Slot Tersedia
          </span>
          <span>
            <AppIcon name="gamepad" /> {{ formatTournamentMode(selectedTournament) }}
          </span>
        </div>
      </div>
    </section>
    </div>

    <div class="tournament-layout">
      <section>
        <SectionTitle kicker="OVERVIEW" title="Tentang &amp; Regulasi Turnamen" />
        <div class="content-card prose markdown-body" style="margin-bottom: 18px;">
          <div v-if="selectedTournament.description" class="tourney-description-box">
            <h3>Keterangan Penyelenggara</h3>
            <p class="tourney-description-text">{{ selectedTournament.description }}</p>
            <hr />
          </div>
          <template v-if="selectedTournament.match_format === 'battle_royale'">
            <p>
              <strong>{{ selectedTournament.name }}</strong> menggunakan format <em>Battle Royale</em>
              (<code>{{ formatTournamentMode(selectedTournament) }}</code>) dengan kapasitas maksimal
              <code>{{ selectedTournament.total_slots }} {{ participantUnit(selectedTournament).toUpperCase() }}</code>.
              Seluruh peserta bertanding bersama di dalam lobby untuk mengumpulkan poin peringkat (<em>Placement</em>) dan poin eliminasi (<em>Kill</em>).
            </p>
            <h3>Sistem Penilaian Poin</h3>
            <table>
              <thead>
                <tr>
                  <th>Kategori</th>
                  <th>Poin</th>
                  <th>Keterangan</th>
                </tr>
              </thead>
              <tbody>
                <tr>
                  <td><strong>Eliminasi (Kill)</strong></td>
                  <td><code>+1 Poin / Kill</code></td>
                  <td>Berlaku untuk setiap eliminasi resmi di dalam lobby</td>
                </tr>
                <tr>
                  <td><strong>Rank #1 (WWCD / Booyah)</strong></td>
                  <td><code>+10 Poin</code></td>
                  <td>Pemenang utama lobby</td>
                </tr>
                <tr>
                  <td><strong>Rank #2 / #3 / #4</strong></td>
                  <td><code>+6 / +5 / +4 Poin</code></td>
                  <td>Peringkat papan atas lobby</td>
                </tr>
                <tr>
                  <td><strong>Rank #5 / #6 / #7–#8</strong></td>
                  <td><code>+3 / +2 / +1 Poin</code></td>
                  <td>Poin tambahan bertahan hidup</td>
                </tr>
              </tbody>
            </table>
          </template>

          <template v-else-if="selectedTournament.match_format === 'single_player'">
            <p>
              <strong>{{ selectedTournament.name }}</strong> adalah turnamen <em>Single Player 1v1</em> untuk
              <code>{{ selectedTournament.total_slots }} PEMAIN SOLO</code>. Pemain cukup login dan langsung mendaftar secara individu tanpa harus tergabung dalam tim.
            </p>
            <blockquote>
              <p>
                <strong>Mode Solo 1v1:</strong> Sistem bracket otomatis memasangkan pemain secara head-to-head dengan format seri <code>BO1</code>, <code>BO3</code>, atau <code>BO5</code> sesuai kebijakan admin.
              </p>
            </blockquote>
          </template>

          <template v-else>
            <p>
              <strong>{{ selectedTournament.name }}</strong> mempertemukan <code>{{ selectedTournament.total_slots }} TIM</code> terbaik dalam format <em>Squad vs Squad</em> (<code>{{ selectedTournament.team_size }}v{{ selectedTournament.team_size }}</code>). Setiap tim wajib memiliki kapten aktif untuk melakukan registrasi ke dalam bracket pertandingan.
            </p>
            <blockquote>
              <p>
                <strong>Catatan Kompetisi:</strong> Pastikan seluruh anggota roster telah bergabung di halaman <code>Tim Saya</code> sebelum kapten mengunci pendaftaran turnamen.
              </p>
            </blockquote>
          </template>
        </div>

        <!-- KLASEMEN / LEADERBOARD (KHUSUS BATTLE ROYALE ATAU JIKA ADA DATA) -->
        <template v-if="selectedTournament.match_format === 'battle_royale' && leaderboard.length > 0">
          <SectionTitle kicker="STANDINGS" title="Klasemen Sementara" />
          <div class="leaderboard-table-wrap" style="margin: 12px 0 22px;">
            <table class="leaderboard-table">
              <thead>
                <tr>
                  <th>RANK</th>
                  <th>{{ participantUnit(selectedTournament).toUpperCase() }}</th>
                  <th>MAIN</th>
                  <th>WWCD</th>
                  <th>KILLS</th>
                  <th>PLACE</th>
                  <th>TOTAL</th>
                </tr>
              </thead>
              <tbody>
                <tr v-for="row in leaderboard" :key="row.participant_id" :class="{ 'top-rank': row.rank <= 3 }">
                  <td><span :class="['rank-badge', `r${row.rank}`]">#{{ row.rank }}</span></td>
                  <td><strong>{{ row.participant_name }}</strong></td>
                  <td>{{ row.matches_played }}</td>
                  <td>{{ row.wins }}</td>
                  <td>{{ row.total_kills }}</td>
                  <td>{{ row.placement_points }}</td>
                  <td class="pts-col"><strong>{{ row.total_points }}</strong></td>
                </tr>
              </tbody>
            </table>
          </div>
        </template>

        <SectionTitle
          kicker="PARTICIPANTS"
          :title="`${participantUnit(selectedTournament)} Terdaftar (${registeredTeams.length})`"
        />
        <div v-if="registeredTeams.length > 0" class="roster-list" style="margin-top: 14px;">
          <article
            v-for="(item, idx) in registeredTeams"
            :key="item.team_id"
            class="roster-row"
          >
            <div :class="`avatar large av${idx % 4}`">
              {{ item.team_name.slice(0, 2).toUpperCase() }}
            </div>
            <div class="member-name">
              <strong>{{ item.team_name }}</strong>
              <small v-if="selectedTournament.participant_type === 'solo'">
                Solo Player • MMR {{ item.mmr_point ?? 1000 }}
              </small>
              <small v-else>
                Kapten: {{ item.captain_username || '-' }}
              </small>
            </div>
            <div class="member-role">
              <span>TERDAFTAR</span>
              <strong>{{ item.registered_at.slice(0, 10) }}</strong>
            </div>
            <StatusBadge tone="green">Terverifikasi</StatusBadge>
          </article>
        </div>
        <div v-else class="empty-state" style="min-height: 200px; margin-top: 14px;">
          <div>
            <AppIcon name="users" :size="28" />
          </div>
          <h3>Belum ada {{ participantUnit(selectedTournament).toLowerCase() }} peserta</h3>
          <p>Jadilah yang pertama mendaftar ke turnamen ini melalui kartu pendaftaran di samping.</p>
        </div>
      </section>

      <aside class="tournament-sidebar">
        <SectionTitle
          kicker="REGISTRATION"
          :title="selectedTournament.participant_type === 'solo' ? 'Pendaftaran Solo' : 'Pendaftaran Tim'"
        />
        <div class="register-card">
          <span class="eyebrow">
            <i /> STATUS KUOTA &amp; SLOT
          </span>
          <div class="slot-count">
            <strong>{{ filledSlots }}</strong>
            <span>
              / {{ selectedTournament.total_slots }}
              <br />
              {{ participantUnit(selectedTournament).toUpperCase() }} TERDAFTAR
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

          <!-- PENDAFTARAN SOLO (SINGLE PLAYER / BR SOLO) -->
          <template v-if="selectedTournament.participant_type === 'solo'">
            <template v-if="auth.username">
              <div v-if="isAlreadyRegisteredSolo" class="solo-registered-box">
                <AppIcon name="check" :size="16" />
                <span>Akun <strong>{{ auth.username }}</strong> sudah terdaftar di turnamen ini!</span>
              </div>
              <button
                v-else
                class="btn primary full"
                :disabled="loading || selectedTournament.available_slots <= 0 || selectedTournament.status !== 'open'"
                @click="handleRegisterSolo(selectedTournament.name)"
              >
                {{ loading ? 'Mendaftarkan...' : `Daftar Solo sebagai ${auth.username}` }}
                <AppIcon name="arrow" />
              </button>
            </template>
            <p v-else style="font-size: 12px; color: var(--muted); margin-bottom: 14px;">
              Silakan login untuk langsung mendaftar sebagai peserta solo.
            </p>
          </template>

          <!-- PENDAFTARAN TIM (SQUAD VS SQUAD / BR SQUAD) -->
          <template v-else>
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
                :disabled="!selectedTeamToRegister || loading || selectedTournament.available_slots <= 0 || selectedTournament.status !== 'open'"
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
          </template>

          <button
            class="btn ghost full"
            style="margin-top: 10px;"
            @click="router.push('/schedule')"
          >
            Lihat Jadwal &amp; Klasemen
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
    <div class="page-sticky-header">
      <section class="tournament-browser-head">
      <div>
        <span class="eyebrow">
          <i /> COMPETE &amp; GROW
        </span>
        <h2>
          TEMUKAN TURNAMEN <em>BERIKUTNYA.</em>
        </h2>
        <p>
          Tersedia kompetisi Squad vs Squad, Single Player 1v1, dan Battle Royale. Pilih turnamen untuk melihat aturan, klasemen, dan mendaftar.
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

      <div class="format-filter-bar" role="group" aria-label="Filter format turnamen">
        <button type="button" :class="{ active: formatFilter === 'all' }" @click="formatFilter = 'all'">
          Semua
        </button>
        <button type="button" :class="{ active: formatFilter === 'squad_vs_squad' }" @click="formatFilter = 'squad_vs_squad'">
          Squad vs Squad
        </button>
        <button type="button" :class="{ active: formatFilter === 'single_player' }" @click="formatFilter = 'single_player'">
          Single Player
        </button>
        <button type="button" :class="{ active: formatFilter === 'battle_royale' }" @click="formatFilter = 'battle_royale'">
          Battle Royale
        </button>
      </div>
    </div>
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
          <span :class="['mode-chip', tournament.match_format]">
            {{ formatTournamentMode(tournament) }}
          </span>
          <h3>{{ tournament.name }}</h3>
          <p v-if="tournament.description">
            {{ tournament.description }}
          </p>
          <p v-else-if="tournament.match_format === 'battle_royale'">
            Multi-Lobby Battle Royale • Sistem Poin Rank &amp; Kill
          </p>
          <p v-else-if="tournament.match_format === 'single_player'">
            1v1 Solo Bracket • Daftar langsung tanpa tim
          </p>
          <p v-else>
            Team Head-to-Head • Bracket Kompetitif {{ tournament.team_size }}v{{ tournament.team_size }}
          </p>
          <div class="catalog-meta">
            <div>
              <small>STATUS</small>
              <strong>{{ tournament.status?.toUpperCase() || 'OPEN' }}</strong>
            </div>
            <span>
              {{ tournament.total_slots - tournament.available_slots }}/{{ tournament.total_slots }} {{ participantUnit(tournament).toUpperCase() }}
            </span>
          </div>
          <div class="progress">
            <i :style="{ width: `${slotPercentage(tournament)}%` }" />
          </div>
          <span class="catalog-link">
            Lihat Detail &amp; Daftar <AppIcon name="arrow" :size="16" />
          </span>
        </div>
      </button>
    </div>

    <div v-else class="empty-state">
      <div>
        <AppIcon name="search" :size="30" />
      </div>
      <h3>Turnamen tidak ditemukan</h3>
      <p>Belum ada turnamen yang sesuai dengan filter atau kata kunci pencarianmu.</p>
    </div>
  </div>
  </transition>
</template>

<script setup lang="ts">
import { ref, computed, watch, onMounted } from 'vue'
import { useRouter } from 'vue-router'
import {
  api,
  getStoredAuth,
  formatTournamentMode,
  participantUnit,
  ApiTournament,
  ApiTournamentTeam,
  ApiTeamSummary,
  ApiLeaderboardEntry,
  MatchFormat,
} from '../api'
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
const leaderboard = ref<ApiLeaderboardEntry[]>([])
const myTeams = ref<ApiTeamSummary[]>([])
const selectedTeamToRegister = ref('')
const searchTournament = ref('')
const formatFilter = ref<'all' | MatchFormat>('all')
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

const isAlreadyRegisteredSolo = computed(() => {
  if (!auth.value.username) return false
  return registeredTeams.value.some(
    (p) => p.team_name.toLowerCase() === auth.value.username?.toLowerCase()
  )
})

const visibleTournaments = computed(() =>
  tournaments.value.filter((t) => {
    if (formatFilter.value !== 'all' && t.match_format !== formatFilter.value) return false
    return t.name.toLowerCase().includes(searchTournament.value.toLowerCase())
  })
)

const loadTournaments = async () => {
  const res = await api.getTournaments()
  if (res.ok && res.data) tournaments.value = res.data
}

const refreshSelectedDetail = async (tourney: ApiTournament) => {
  const [teamsRes, lbRes] = await Promise.all([
    api.getTournamentTeams(tourney.name),
    tourney.match_format === 'battle_royale'
      ? api.getTournamentLeaderboard(tourney.name)
      : Promise.resolve({ ok: true, status: 200, data: [] as ApiLeaderboardEntry[] }),
  ])
  registeredTeams.value = teamsRes.ok && teamsRes.data ? teamsRes.data : []
  leaderboard.value = lbRes.ok && lbRes.data ? lbRes.data : []
}

watch(selectedTournament, async (newVal) => {
  window.scrollTo({ top: 0, behavior: 'auto' })
  if (newVal) {
    await refreshSelectedDetail(newVal)
  } else {
    registeredTeams.value = []
    leaderboard.value = []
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
    await loadTournaments()
    const updated = tournaments.value.find((t) => t.name === tournamentName)
    if (updated) {
      selectedTournament.value = updated
      await refreshSelectedDetail(updated)
    }
  } else {
    emit('toast', res.message || 'Gagal mendaftarkan tim ke turnamen')
  }
}

const handleRegisterSolo = async (tournamentName: string) => {
  if (!auth.value.username) {
    emit('toast', 'Silakan login terlebih dahulu untuk mendaftar solo.')
    return
  }
  loading.value = true
  const res = await api.registerSoloTournament(tournamentName)
  loading.value = false
  if (res.ok) {
    emit('toast', `Berhasil mendaftar solo ke ${tournamentName}!`)
    await loadTournaments()
    const updated = tournaments.value.find((t) => t.name === tournamentName)
    if (updated) {
      selectedTournament.value = updated
      await refreshSelectedDetail(updated)
    }
  } else {
    emit('toast', res.message || 'Gagal mendaftar ke turnamen solo')
  }
}
</script>
