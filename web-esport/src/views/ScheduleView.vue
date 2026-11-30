<template>
  <div class="page" @click="dropdownOpen = false">
    <div class="schedule-head">
      <div>
        <span class="eyebrow">
          <i /> BRACKET &amp; MATCHES
        </span>
        <h2>
          JADWAL <em>PERTANDINGAN</em>
        </h2>
        <p>Pantau urutan ronde, jadwal waktu tanding, dan hasil pemenang dari setiap pertandingan.</p>
      </div>

      <!-- CUSTOM TOURNAMENT PICKER -->
      <div class="tournament-picker-wrap" @click.stop>
        <span class="picker-kicker">
          <AppIcon name="trophy" :size="13" /> TURNAMEN AKTIF
        </span>

        <button
          type="button"
          :class="['tournament-picker-trigger', { open: dropdownOpen }]"
          :disabled="tournaments.length === 0"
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
              ID #{{ currentTournamentObj.id }} • {{ currentTournamentObj.total_slots - currentTournamentObj.available_slots }}/{{ currentTournamentObj.total_slots }} Tim Terdaftar
            </small>
            <small v-else>Pilih kompetisi untuk melihat bracket</small>
          </div>

          <span class="picker-trigger-chevron">
            <AppIcon name="chevron" :size="17" />
          </span>
        </button>

        <transition name="dropdown-pop">
          <div
            v-if="dropdownOpen && tournaments.length > 0"
            class="tournament-picker-menu"
            role="listbox"
          >
            <div class="picker-menu-head">
              <span>PILIH KOMPETISI ({{ tournaments.length }})</span>
            </div>
            <div class="picker-menu-list">
              <button
                v-for="t in tournaments"
                :key="t.id"
                type="button"
                role="option"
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
                    ID #{{ t.id }} • {{ t.total_slots - t.available_slots }}/{{ t.total_slots }} Tim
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
    </div>

    <!-- QUICK SWITCH TOURNAMENT PILLS -->
    <div v-if="tournaments.length > 1" class="tournament-pill-bar" role="tablist" aria-label="Filter turnamen cepat">
      <button
        v-for="t in tournaments"
        :key="t.id"
        type="button"
        role="tab"
        :aria-selected="selectedTournament === t.name"
        :class="['tournament-pill', { active: selectedTournament === t.name }]"
        @click="selectTournament(t.name)"
      >
        <span class="pill-dot" />
        <span>{{ t.name }}</span>
        <small>{{ t.total_slots - t.available_slots }}/{{ t.total_slots }}</small>
      </button>
    </div>

    <section class="match-day" style="margin-top: 20px;">
      <SectionTitle
        :kicker="selectedTournament ? selectedTournament.toUpperCase() : 'TURNAMEN'"
        :title="`Jadwal Pertandingan (${matches.length} Match)`"
      />

      <transition name="page-view" mode="out-in">
        <div v-if="loading" key="loading" class="schedule-loading">
          <div class="loading-spinner" />
          <p>Memuat jadwal pertandingan...</p>
        </div>

        <div v-else-if="matches.length > 0" :key="selectedTournament" class="matches">
          <article
            v-for="(m, index) in matches"
            :key="m.id"
            class="match-card"
            :style="{ animationDelay: `${index * 65}ms` }"
          >
            <div class="match-time">
              <strong>{{ m.schedule_time ? m.schedule_time.slice(11, 16) : 'TBD' }}</strong>
              <span>{{ m.schedule_time ? m.schedule_time.slice(0, 10) : 'WIB' }}</span>
              <StatusBadge v-if="m.winner_name" tone="blue">WIN: {{ m.winner_name }}</StatusBadge>
              <StatusBadge v-else tone="orange">{{ m.status || 'Scheduled' }}</StatusBadge>
            </div>
            <div class="match-main">
              <div class="match-id">
                <span>MATCH #{{ m.id }}</span>
                <small>Ronde {{ m.round_number }}</small>
              </div>
              <div class="versus">
                <div :class="{ 'winner-team': m.winner_name === m.team1_name }">
                  <strong :style="{ color: m.winner_name === m.team1_name ? 'var(--lime)' : 'inherit' }">
                    {{ m.team1_name }}
                  </strong>
                  <span class="mini-badge">{{ m.team1_name.slice(0, 2).toUpperCase() }}</span>
                </div>
                <b>VS</b>
                <div :class="{ 'winner-team': m.winner_name === m.team2_name }">
                  <span class="mini-badge alt">{{ m.team2_name.slice(0, 2).toUpperCase() }}</span>
                  <strong :style="{ color: m.winner_name === m.team2_name ? 'var(--lime)' : 'inherit' }">
                    {{ m.team2_name }}
                  </strong>
                </div>
              </div>
            </div>
          </article>
        </div>

        <div v-else :key="`empty-${selectedTournament}`" class="empty-state">
          <div>
            <AppIcon name="calendar" :size="30" />
          </div>
          <h3>Belum ada jadwal pertandingan</h3>
          <p>Jadwal pertandingan untuk turnamen ini akan tampil setelah disusun oleh penyelenggara.</p>
        </div>
      </transition>
    </section>
  </div>
</template>

<script setup lang="ts">
import { ref, computed, watch, onMounted } from 'vue'
import { api, ApiTournament, ApiMatch } from '../api'
import AppIcon from '../components/AppIcon.vue'
import SectionTitle from '../components/SectionTitle.vue'
import StatusBadge from '../components/StatusBadge.vue'

const tournaments = ref<ApiTournament[]>([])
const selectedTournament = ref<string>('')
const matches = ref<ApiMatch[]>([])
const loading = ref(false)
const dropdownOpen = ref(false)

const initialOf = (name: string) => (name.trim().slice(0, 1) || '?').toUpperCase()

const currentTournamentObj = computed(() =>
  tournaments.value.find((t) => t.name === selectedTournament.value) || null
)

const selectTournament = (name: string) => {
  selectedTournament.value = name
  dropdownOpen.value = false
}

const loadMatches = async (tourneyName: string) => {
  if (!tourneyName) return
  loading.value = true
  const res = await api.getTournamentMatches(tourneyName)
  loading.value = false
  if (res.ok && res.data) {
    matches.value = res.data
  } else {
    matches.value = []
  }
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
