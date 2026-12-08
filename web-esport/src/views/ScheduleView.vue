<template>
  <div class="page schedule-page" @click="dropdownOpen = false">
    <div class="page-sticky-header schedule-sticky-header">
      <!-- SCHEDULE HERO BANNER -->
      <section class="schedule-hero">
      <div class="schedule-hero-bg" aria-hidden="true" />

      <div class="schedule-hero-copy">
        <span class="eyebrow">
          <i /> BRACKET, LOBBY &amp; MATCH SCHEDULE
        </span>
        <h2>
          JADWAL <em>PERTANDINGAN.</em>
        </h2>
        <p>
          Pantau pembagian ronde, waktu tanding, skor H2H, hingga hasil lobby &amp; klasemen poin Battle Royale secara real-time.
        </p>
      </div>

      <!-- GLASSMORPHIC TOURNAMENT PICKER CARD -->
      <div class="tournament-picker-wrap" @click.stop>
        <div
          :class="['tournament-picker-card', { open: dropdownOpen, disabled: tournaments.length === 0 }]"
        >
          <div class="picker-card-top">
            <span class="picker-kicker">
              <AppIcon name="trophy" :size="12" /> TURNAMEN AKTIF
            </span>
            <span
              v-if="currentTournamentObj"
              :class="['picker-live-pill', currentTournamentObj.status === 'open' ? 'open' : 'other']"
            >
              <i /> {{ currentTournamentObj.status || 'open' }}
            </span>
          </div>

          <button
            type="button"
            class="tournament-picker-trigger"
            :disabled="tournaments.length === 0"
            :title="selectedTournament || undefined"
            aria-haspopup="listbox"
            :aria-expanded="dropdownOpen"
            @click="dropdownOpen = !dropdownOpen"
          >
            <div class="picker-trigger-badge">
              <img
                v-if="currentTournamentObj?.poster_image"
                :src="currentTournamentObj.poster_image"
                alt=""
              />
              <span v-else>{{ initialOf(selectedTournament || 'T') }}</span>
            </div>

            <div class="picker-trigger-copy">
              <strong>{{ selectedTournament || 'Belum Ada Turnamen' }}</strong>
              <small v-if="currentTournamentObj">
                {{ formatTournamentMode(currentTournamentObj) }} • {{ filledSlots(currentTournamentObj) }}/{{ currentTournamentObj.total_slots }} {{ participantUnit(currentTournamentObj) }}
              </small>
              <small v-else>Belum ada kompetisi terdaftar</small>
            </div>

            <span class="picker-trigger-chevron">
              <AppIcon name="chevron" :size="16" />
            </span>
          </button>

          <div v-if="currentTournamentObj" class="picker-card-progress">
            <div class="progress">
              <i :style="{ width: `${slotPercent(currentTournamentObj)}%` }" />
            </div>
            <span>{{ slotPercent(currentTournamentObj) }}% terisi</span>
          </div>
        </div>

        <transition name="dropdown-pop">
          <div
            v-if="dropdownOpen && tournaments.length > 0"
            class="tournament-picker-menu"
            role="listbox"
          >
            <div class="picker-menu-head">
              <span>PILIH TURNAMEN ({{ tournaments.length }})</span>
            </div>
            <div class="picker-menu-list">
              <button
                v-for="t in tournaments"
                :key="t.id"
                type="button"
                role="option"
                :title="t.name"
                :aria-selected="selectedTournament === t.name"
                :class="['picker-menu-item', { active: selectedTournament === t.name }]"
                @click="selectTournament(t.name)"
              >
                <div class="picker-item-badge">
                  <img v-if="t.poster_image" :src="t.poster_image" alt="" />
                  <span v-else>{{ initialOf(t.name) }}</span>
                </div>
                <div class="picker-item-copy">
                  <strong>{{ t.name }}</strong>
                  <small>
                    {{ formatTournamentMode(t) }} • {{ filledSlots(t) }}/{{ t.total_slots }} {{ participantUnit(t) }}
                  </small>
                </div>
                <span :class="['picker-item-status', t.status === 'open' ? 'open' : 'other']">
                  {{ t.status || 'open' }}
                </span>
                <span v-if="selectedTournament === t.name" class="picker-item-check">
                  <AppIcon name="check" :size="15" />
                </span>
              </button>
            </div>
          </div>
        </transition>
      </div>
    </section>

    <!-- QUICK TOURNAMENT SWITCHER PILLS + SUMMARY (STICKY GROUP ON MOBILE) -->
    <div class="schedule-sticky-info">
    <div
      v-if="tournaments.length > 1"
      class="tournament-pill-bar"
      role="tablist"
      aria-label="Pilih cepat turnamen"
    >
      <button
        v-for="t in tournaments"
        :key="t.id"
        type="button"
        role="tab"
        :title="t.name"
        :aria-selected="selectedTournament === t.name"
        :class="['tournament-pill', { active: selectedTournament === t.name }]"
        @click="selectTournament(t.name)"
      >
        <span class="pill-dot" />
        <span class="pill-label">{{ t.name }}</span>
        <small>{{ filledSlots(t) }}/{{ t.total_slots }}</small>
      </button>
    </div>

    <!-- SCHEDULE OVERVIEW STATS -->
    <section class="schedule-summary-grid">
      <article class="schedule-stat">
        <div class="stat-icon">
          <AppIcon name="swords" :size="18" />
        </div>
        <div>
          <span>{{ isBattleRoyale ? 'TOTAL LOBBY' : 'TOTAL MATCH' }}</span>
          <strong>{{ matches.length }}</strong>
        </div>
      </article>
      <article class="schedule-stat">
        <div class="stat-icon c3">
          <AppIcon name="clock" :size="18" />
        </div>
        <div>
          <span>TERJADWAL</span>
          <strong>{{ upcomingCount }}</strong>
        </div>
      </article>
      <article class="schedule-stat">
        <div class="stat-icon c2">
          <AppIcon name="check" :size="18" />
        </div>
        <div>
          <span>SELESAI</span>
          <strong>{{ completedCount }}</strong>
        </div>
      </article>
      <article class="schedule-stat">
        <div class="stat-icon c1">
          <AppIcon name="trophy" :size="18" />
        </div>
        <div>
          <span>FORMAT</span>
          <strong class="schedule-stat-mode" :title="currentTournamentObj ? formatTournamentMode(currentTournamentObj) : '-'">
            {{ currentTournamentObj ? formatTournamentMode(currentTournamentObj) : '-' }}
          </strong>
        </div>
      </article>
    </section>
    </div>
    </div>

    <!-- BATTLE ROYALE TOURNAMENT LEADERBOARD -->
    <section v-if="isBattleRoyale && leaderboard.length > 0" class="br-leaderboard-section">
      <SectionTitle
        :kicker="selectedTournament ? selectedTournament.toUpperCase() : 'KLASEMEN'"
        title="Klasemen Poin Battle Royale"
      />
      <div class="leaderboard-table-wrap">
        <table class="leaderboard-table">
          <thead>
            <tr>
              <th>RANK</th>
              <th>{{ currentTournamentObj ? participantUnit(currentTournamentObj).toUpperCase() : 'PESERTA' }}</th>
              <th>MAIN</th>
              <th>WWCD (#1)</th>
              <th>KILLS</th>
              <th>PLACE PTS</th>
              <th>KILL PTS</th>
              <th>TOTAL POIN</th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="row in leaderboard"
              :key="row.participant_id"
              :class="{ 'top-rank': row.rank <= 3 }"
            >
              <td><span :class="['rank-badge', `r${row.rank}`]">#{{ row.rank }}</span></td>
              <td><strong>{{ row.participant_name }}</strong></td>
              <td>{{ row.matches_played }}</td>
              <td>{{ row.wins }}</td>
              <td>{{ row.total_kills }}</td>
              <td>{{ row.placement_points }}</td>
              <td>{{ row.kill_points }}</td>
              <td class="pts-col"><strong>{{ row.total_points }}</strong></td>
            </tr>
          </tbody>
        </table>
      </div>
    </section>

    <!-- MATCH LIST & FILTERS -->
    <section class="schedule-content">
      <div class="schedule-toolbar">
        <SectionTitle
          :kicker="selectedTournament ? selectedTournament.toUpperCase() : 'DAFTAR PERTANDINGAN'"
          :title="`${isBattleRoyale ? 'Jadwal & Hasil Lobby' : 'Bagan & Jadwal'} (${filteredMatches.length})`"
        />

        <div v-if="matches.length > 0" class="schedule-filters">
          <div class="status-filter-group" role="group" aria-label="Filter status match">
            <button
              type="button"
              :class="{ active: statusFilter === 'all' }"
              @click="statusFilter = 'all'"
            >
              Semua <span>{{ matches.length }}</span>
            </button>
            <button
              type="button"
              :class="{ active: statusFilter === 'upcoming' }"
              @click="statusFilter = 'upcoming'"
            >
              Terjadwal <span>{{ upcomingCount }}</span>
            </button>
            <button
              type="button"
              :class="{ active: statusFilter === 'completed' }"
              @click="statusFilter = 'completed'"
            >
              Selesai <span>{{ completedCount }}</span>
            </button>
          </div>

          <div v-if="uniqueRounds.length > 1" class="round-filter-group" role="group" aria-label="Filter ronde">
            <button
              type="button"
              :class="{ active: roundFilter === null }"
              @click="roundFilter = null"
            >
              Semua Ronde
            </button>
            <button
              v-for="r in uniqueRounds"
              :key="r"
              type="button"
              :class="{ active: roundFilter === r }"
              @click="roundFilter = r"
            >
              R{{ r }}
            </button>
          </div>
        </div>
      </div>

      <transition name="page-view" mode="out-in">
        <!-- LOADING -->
        <div v-if="loading" key="loading" class="schedule-loading">
          <div class="loading-spinner" />
          <p>Memuat jadwal pertandingan...</p>
        </div>

        <!-- GROUPED ROUNDS & MATCH CARDS -->
        <div
          v-else-if="groupedMatches.length > 0"
          :key="`${selectedTournament}-${statusFilter}-${roundFilter}`"
          class="rounds-stack"
        >
          <div
            v-for="group in groupedMatches"
            :key="group.round"
            class="round-section"
          >
            <div class="round-header">
              <div class="round-header-badge">
                <AppIcon name="swords" :size="14" />
                <span>{{ isBattleRoyale ? `HARI / RONDE ${group.round}` : `RONDE ${group.round}` }}</span>
              </div>
              <div class="round-header-line" />
              <small>{{ group.items.length }} {{ isBattleRoyale ? 'Lobby' : 'Pertandingan' }}</small>
            </div>

            <div class="matches-pro-grid">
              <template v-for="(m, idx) in group.items" :key="m.id">
                <!-- BATTLE ROYALE LOBBY CARD -->
                <article
                  v-if="m.match_format === 'battle_royale'"
                  :class="['match-card-pro br-lobby-card', { finished: m.status === 'completed' }]"
                  :style="{ animationDelay: `${idx * 65}ms` }"
                >
                  <div class="match-card-top">
                    <div class="match-meta-left">
                      <span class="match-code-tag">{{ m.lobby_name || `LOBBY #${m.id}` }}</span>
                      <span class="match-dot-sep" />
                      <span class="match-datetime">
                        <AppIcon name="clock" :size="13" />
                        <template v-if="m.schedule_time">
                          {{ formatDate(m.schedule_time) }} • <b>{{ m.schedule_time.slice(11, 16) }} WIB</b>
                        </template>
                        <template v-else>
                          Jadwal Menunggu Konfirmasi (TBD)
                        </template>
                      </span>
                    </div>
                    <StatusBadge v-if="m.status === 'completed'" tone="blue">
                      Selesai
                    </StatusBadge>
                    <StatusBadge v-else tone="orange">
                      {{ m.status || 'Terjadwal' }}
                    </StatusBadge>
                  </div>

                  <div class="br-lobby-body">
                    <div v-if="m.status === 'completed' && m.lobby_results.length > 0" class="br-lobby-table-wrap">
                      <table class="br-lobby-table">
                        <thead>
                          <tr>
                            <th>RANK</th>
                            <th>{{ m.participant_type === 'solo' ? 'PEMAIN' : 'SQUAD' }}</th>
                            <th>KILLS</th>
                            <th>PLACE PTS</th>
                            <th>KILL PTS</th>
                            <th>TOTAL</th>
                          </tr>
                        </thead>
                        <tbody>
                          <tr
                            v-for="r in m.lobby_results"
                            :key="r.participant_id"
                            :class="{ 'top-rank': (r.placement || 99) <= 3 }"
                          >
                            <td>
                              <span :class="['rank-badge', `r${r.placement || 0}`]">
                                #{{ r.placement || '-' }}
                              </span>
                            </td>
                            <td>
                              <strong>{{ r.name }}</strong>
                            </td>
                            <td>{{ r.kills }}</td>
                            <td>{{ r.placement_points }}</td>
                            <td>{{ r.kill_points }}</td>
                            <td class="pts-col"><strong>{{ r.total_points }}</strong></td>
                          </tr>
                        </tbody>
                      </table>
                    </div>
                    <div v-else class="br-lobby-waiting">
                      <AppIcon name="users" :size="18" />
                      <span>
                        <strong>{{ m.lobby_results.length }} {{ m.participant_type === 'solo' ? 'pemain' : 'squad' }}</strong> terdaftar di lobby ini — hasil peringkat &amp; kill akan tampil setelah match selesai.
                      </span>
                    </div>
                  </div>
                </article>

                <!-- HEAD-TO-HEAD CARD (SQUAD VS SQUAD / SINGLE PLAYER 1v1) -->
                <article
                  v-else
                  :class="['match-card-pro', { finished: Boolean(m.winner_name) }]"
                  :style="{ animationDelay: `${idx * 65}ms` }"
                >
                  <div class="match-card-top">
                    <div class="match-meta-left">
                      <span class="match-code-tag">MATCH #{{ m.id }}</span>
                      <span class="bo-chip">BO{{ m.best_of || 1 }}</span>
                      <span class="match-dot-sep" />
                      <span class="match-datetime">
                        <AppIcon name="clock" :size="13" />
                        <template v-if="m.schedule_time">
                          {{ formatDate(m.schedule_time) }} • <b>{{ m.schedule_time.slice(11, 16) }} WIB</b>
                        </template>
                        <template v-else>
                          Jadwal Menunggu Konfirmasi (TBD)
                        </template>
                      </span>
                    </div>
                    <StatusBadge v-if="m.winner_name" tone="blue">
                      Selesai
                    </StatusBadge>
                    <StatusBadge v-else tone="orange">
                      {{ m.status || 'Terjadwal' }}
                    </StatusBadge>
                  </div>

                  <div class="match-arena">
                    <!-- SIDE 1 -->
                    <div
                      :class="[
                        'match-side left',
                        {
                          winner: m.winner_name === m.team1_name,
                          loser: Boolean(m.winner_name) && m.winner_name !== m.team1_name,
                        },
                      ]"
                    >
                      <div class="team-info">
                        <div class="team-name-row">
                          <span v-if="m.winner_name === m.team1_name" class="winner-pill">
                            <AppIcon name="crown" :size="11" /> WINNER
                          </span>
                          <strong>{{ m.team1_name || 'TBD' }}</strong>
                        </div>
                        <small>
                          {{
                            m.winner_name
                              ? (m.winner_name === m.team1_name ? 'Lolos ke babak berikutnya' : 'Tersingkir')
                              : (m.participant_type === 'solo' ? 'Pemain 1 • Solo' : 'Sisi Biru • Tim 1')
                          }}
                        </small>
                      </div>
                      <div class="team-crest">
                        <span>{{ (m.team1_name || 'TB').slice(0, 2).toUpperCase() }}</span>
                      </div>
                    </div>

                    <!-- CENTER VS / SCORE -->
                    <div class="match-center">
                      <template v-if="m.winner_name">
                        <div class="score-pill">
                          <b :class="{ win: m.winner_name === m.team1_name }">
                            {{ m.score_a > 0 || m.score_b > 0 ? m.score_a : (m.winner_name === m.team1_name ? 'W' : 'L') }}
                          </b>
                          <i>:</i>
                          <b :class="{ win: m.winner_name === m.team2_name }">
                            {{ m.score_a > 0 || m.score_b > 0 ? m.score_b : (m.winner_name === m.team2_name ? 'W' : 'L') }}
                          </b>
                        </div>
                        <small>FINAL • BO{{ m.best_of || 1 }}</small>
                      </template>
                      <template v-else>
                        <div class="vs-medallion">VS</div>
                        <small>{{ m.schedule_time ? m.schedule_time.slice(11, 16) : `BO${m.best_of || 1}` }}</small>
                      </template>
                    </div>

                    <!-- SIDE 2 -->
                    <div
                      :class="[
                        'match-side right',
                        {
                          winner: m.winner_name === m.team2_name,
                          loser: Boolean(m.winner_name) && m.winner_name !== m.team2_name,
                        },
                      ]"
                    >
                      <div class="team-crest alt">
                        <span>{{ (m.team2_name || 'TB').slice(0, 2).toUpperCase() }}</span>
                      </div>
                      <div class="team-info">
                        <div class="team-name-row">
                          <strong>{{ m.team2_name || 'TBD' }}</strong>
                          <span v-if="m.winner_name === m.team2_name" class="winner-pill">
                            <AppIcon name="crown" :size="11" /> WINNER
                          </span>
                        </div>
                        <small>
                          {{
                            m.winner_name
                              ? (m.winner_name === m.team2_name ? 'Lolos ke babak berikutnya' : 'Tersingkir')
                              : (m.participant_type === 'solo' ? 'Pemain 2 • Solo' : 'Sisi Ungu • Tim 2')
                          }}
                        </small>
                      </div>
                    </div>
                  </div>
                </article>
              </template>
            </div>
          </div>
        </div>

        <!-- EMPTY STATE -->
        <div v-else :key="`empty-${selectedTournament}-${statusFilter}-${roundFilter}`" class="empty-state">
          <div>
            <AppIcon name="calendar" :size="28" />
          </div>
          <h3>
            {{ matches.length > 0 ? 'Tidak ada match pada filter ini' : 'Belum ada jadwal pertandingan' }}
          </h3>
          <p>
            {{
              matches.length > 0
                ? 'Coba ubah filter status atau ronde untuk melihat pertandingan lainnya.'
                : 'Jadwal pertandingan untuk turnamen ini akan tampil setelah disusun oleh penyelenggara.'
            }}
          </p>
          <button
            v-if="matches.length > 0 && (statusFilter !== 'all' || roundFilter !== null)"
            class="btn ghost"
            style="margin-top: 14px;"
            @click="resetFilters"
          >
            Reset Filter
          </button>
        </div>
      </transition>
    </section>
  </div>
</template>

<script setup lang="ts">
import { ref, computed, watch, onMounted } from 'vue'
import {
  api,
  formatTournamentMode,
  participantUnit,
  ApiTournament,
  ApiMatch,
  ApiLeaderboardEntry,
} from '../api'
import AppIcon from '../components/AppIcon.vue'
import SectionTitle from '../components/SectionTitle.vue'
import StatusBadge from '../components/StatusBadge.vue'

const tournaments = ref<ApiTournament[]>([])
const selectedTournament = ref<string>('')
const matches = ref<ApiMatch[]>([])
const leaderboard = ref<ApiLeaderboardEntry[]>([])
const loading = ref(false)
const dropdownOpen = ref(false)
const statusFilter = ref<'all' | 'upcoming' | 'completed'>('all')
const roundFilter = ref<number | null>(null)

const initialOf = (name: string) => (name.trim().slice(0, 1) || '?').toUpperCase()

const filledSlots = (t: ApiTournament) => Math.max(0, t.total_slots - t.available_slots)

const slotPercent = (t: ApiTournament) => {
  if (t.total_slots <= 0) return 0
  return Math.min(100, Math.round((filledSlots(t) / t.total_slots) * 100))
}

const formatDate = (iso: string) => {
  const datePart = iso.slice(0, 10)
  const parts = datePart.split('-')
  if (parts.length !== 3) return datePart
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des']
  const monthIdx = parseInt(parts[1], 10) - 1
  return `${parts[2]} ${months[monthIdx] || parts[1]} ${parts[0]}`
}

const currentTournamentObj = computed(() =>
  tournaments.value.find((t) => t.name === selectedTournament.value) || null
)

const isBattleRoyale = computed(
  () => currentTournamentObj.value?.match_format === 'battle_royale'
)

const isMatchDone = (m: ApiMatch) => m.status === 'completed' || Boolean(m.winner_name)

const completedCount = computed(() => matches.value.filter(isMatchDone).length)
const upcomingCount = computed(() => matches.value.filter((m) => !isMatchDone(m)).length)

const uniqueRounds = computed(() => {
  const rounds = Array.from(new Set(matches.value.map((m) => m.round_number)))
  return rounds.sort((a, b) => a - b)
})

const filteredMatches = computed(() =>
  matches.value.filter((m) => {
    if (statusFilter.value === 'completed' && !isMatchDone(m)) return false
    if (statusFilter.value === 'upcoming' && isMatchDone(m)) return false
    if (roundFilter.value !== null && m.round_number !== roundFilter.value) return false
    return true
  })
)

const groupedMatches = computed(() => {
  const map = new Map<number, ApiMatch[]>()
  for (const m of filteredMatches.value) {
    const list = map.get(m.round_number) || []
    list.push(m)
    map.set(m.round_number, list)
  }
  return Array.from(map.entries())
    .sort((a, b) => a[0] - b[0])
    .map(([round, items]) => ({ round, items }))
})

const resetFilters = () => {
  statusFilter.value = 'all'
  roundFilter.value = null
}

const selectTournament = (name: string) => {
  selectedTournament.value = name
  dropdownOpen.value = false
  resetFilters()
}

const loadMatches = async (tourneyName: string) => {
  if (!tourneyName) return
  loading.value = true
  const [mRes, lRes] = await Promise.all([
    api.getTournamentMatches(tourneyName),
    api.getTournamentLeaderboard(tourneyName),
  ])
  loading.value = false
  matches.value = mRes.ok && mRes.data ? mRes.data : []
  leaderboard.value = lRes.ok && lRes.data ? lRes.data : []
}

watch(selectedTournament, (newVal) => {
  if (newVal) loadMatches(newVal)
})

onMounted(async () => {
  const res = await api.getTournaments()
  if (res.ok && res.data && res.data.length > 0) {
    tournaments.value = res.data
    selectedTournament.value = res.data[0].name
  }
})
</script>
