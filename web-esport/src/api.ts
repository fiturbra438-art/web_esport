export interface AuthResponse {
  access_token: string
  token_type: string
  expires_in: number
  user: {
    id: number
    username: string
    role: string
  }
}

export interface UserProfile {
  id: number
  username: string
  mmr_point?: number
  role?: string
}

export type MatchFormat = "squad_vs_squad" | "single_player" | "battle_royale"
export type ParticipantType = "team" | "solo"

export interface ApiTournament {
  id: number
  name: string
  status: string | null
  total_slots: number
  available_slots: number
  poster_image?: string | null
  created_by?: number | null
  match_format: MatchFormat
  participant_type: ParticipantType
  team_size: number
  description?: string | null
}

export function formatTournamentMode(t: Pick<ApiTournament, "match_format" | "participant_type" | "team_size">): string {
  if (t.match_format === "single_player") return "Single Player 1v1"
  if (t.match_format === "battle_royale") {
    return t.participant_type === "solo"
      ? "Battle Royale • Solo"
      : `Battle Royale • Squad ${t.team_size}`
  }
  return `Squad ${t.team_size}v${t.team_size}`
}

export function participantUnit(t: Pick<ApiTournament, "participant_type">): string {
  return t.participant_type === "solo" ? "Pemain" : "Tim"
}

export interface ApiTeamSummary {
  id: number
  name: string
  captain_id: number
  captain_username: string
  member_count: number
}

export interface ApiTeamMember {
  username: string
  status: string
}

export interface ApiTeamDetail {
  id: number
  name: string
  captain_id: number
  members: ApiTeamMember[]
}

export interface ApiTournamentTeam {
  team_id: number
  team_name: string
  captain_id: number | null
  captain_username: string | null
  participant_type?: ParticipantType
  mmr_point?: number | null
  registered_at: string
}

export interface ApiLobbyResult {
  participant_id: number
  name: string
  placement: number | null
  kills: number
  placement_points: number
  kill_points: number
  total_points: number
}

export interface ApiMatch {
  id: number
  round_number: number
  match_format: MatchFormat
  participant_type: ParticipantType
  schedule_time: string | null
  status: string | null
  team1_name: string | null
  team2_name: string | null
  score_a: number
  score_b: number
  best_of: number
  lobby_name: string | null
  winner_name: string | null
  lobby_results: ApiLobbyResult[]
}

export interface ApiLeaderboardEntry {
  rank: number
  participant_id: number
  participant_name: string
  matches_played: number
  wins: number
  total_kills: number
  placement_points: number
  kill_points: number
  total_points: number
}

export function getStoredAuth(): {
  token: string | null
  username: string | null
  role: string | null
} {
  return {
    token: localStorage.getItem("token"),
    username: localStorage.getItem("username"),
    role: localStorage.getItem("role") || "user",
  }
}

export function setStoredAuth(token: string, username: string, role: string = "user") {
  localStorage.setItem("token", token)
  localStorage.setItem("username", username)
  localStorage.setItem("role", role)
}

export function clearStoredAuth() {
  localStorage.removeItem("token")
  localStorage.removeItem("username")
  localStorage.removeItem("role")
}

export async function apiRequest<T = any>(
  endpoint: string,
  options: {
    method?: string
    body?: any
    requiresAuth?: boolean
  } = {}
): Promise<{ ok: boolean; status: number; data?: T; message?: string }> {
  const { method = "GET", body, requiresAuth = false } = options
  const headers: Record<string, string> = {
    "Content-Type": "application/json",
  }

  if (requiresAuth) {
    const token = localStorage.getItem("token")
    if (token) {
      headers["Authorization"] = `Bearer ${token}`
    }
  }

  try {
    const res = await fetch(endpoint, {
      method,
      headers,
      body: body ? JSON.stringify(body) : undefined,
    })

    const contentType = res.headers.get("content-type")
    const isJson = contentType && contentType.includes("application/json")
    const resData = isJson ? await res.json() : await res.text()

    if (!res.ok) {
      const errMsg =
        typeof resData === "object" && (resData?.message || resData?.error)
          ? resData.message || resData.error
          : `Error HTTP ${res.status}`
      return { ok: false, status: res.status, message: errMsg }
    }

    return {
      ok: true,
      status: res.status,
      data: (typeof resData === "object" && "data" in resData ? resData.data : resData) as T,
      message: typeof resData === "object" && "message" in resData ? resData.message : undefined,
    }
  } catch (err: any) {
    return {
      ok: false,
      status: 0,
      message: err?.message || "Gagal menghubungi backend Rust API",
    }
  }
}

export const api = {
  checkHealth: () => apiRequest<{ status: string }>("/api/health"),

  // Auth & Profile
  register: (username: string, password: string, mmr_point = 1000) =>
    apiRequest("/api/users", { method: "POST", body: { username, password, mmr_point } }),

  login: (username: string, password: string) =>
    apiRequest<AuthResponse>("/api/auth/login", {
      method: "POST",
      body: { username, password },
    }),

  getProfileByUsername: (username: string) =>
    apiRequest<UserProfile>(`/api/users/by-username/${encodeURIComponent(username)}`),

  updateUsername: (username: string) =>
    apiRequest("/api/users/me", {
      method: "PUT",
      body: { username },
      requiresAuth: true,
    }),

  // Tournaments
  getTournaments: () => apiRequest<ApiTournament[]>("/api/tournaments"),

  getAdminTournaments: () =>
    apiRequest<ApiTournament[]>("/api/admin/tournaments", {
      requiresAuth: true,
    }),

  createTournament: (
    name: string,
    max_teams: number,
    poster_image?: string | null,
    options?: {
      match_format?: MatchFormat
      participant_type?: ParticipantType
      team_size?: number
      description?: string | null
    }
  ) =>
    apiRequest<ApiTournament>("/api/tournaments", {
      method: "POST",
      body: {
        name,
        max_teams,
        poster_image: poster_image || null,
        match_format: options?.match_format || "squad_vs_squad",
        participant_type: options?.participant_type,
        team_size: options?.team_size,
        description: options?.description ?? null,
      },
      requiresAuth: true,
    }),

  updateTournament: (
    id: number,
    payload: {
      name: string
      max_teams: number
      status: string
      poster_image?: string | null
      clear_poster?: boolean
      match_format?: MatchFormat
      participant_type?: ParticipantType
      team_size?: number
      description?: string | null
    }
  ) =>
    apiRequest<ApiTournament>(`/api/admin/tournaments/${id}`, {
      method: "PUT",
      body: payload,
      requiresAuth: true,
    }),

  deleteTournament: (name: string) =>
    apiRequest(`/api/tournaments/${encodeURIComponent(name)}`, {
      method: "DELETE",
      requiresAuth: true,
    }),

  registerTournament: (tournament_name: string, team_name: string) =>
    apiRequest("/api/tournaments/register", {
      method: "POST",
      body: { tournament_name, team_name },
      requiresAuth: true,
    }),

  registerSoloTournament: (tournament_name: string) =>
    apiRequest("/api/tournaments/register-solo", {
      method: "POST",
      body: { tournament_name },
      requiresAuth: true,
    }),

  getTournamentTeams: (tournament_name: string) =>
    apiRequest<ApiTournamentTeam[]>(
      `/api/tournaments/by-name/${encodeURIComponent(tournament_name)}/teams`
    ),

  getTournamentTeamsById: (tournament_id: number) =>
    apiRequest<ApiTournamentTeam[]>(`/api/tournaments/${tournament_id}/teams`),

  getTournamentMatches: (tournament_name: string) =>
    apiRequest<ApiMatch[]>(
      `/api/tournaments/by-name/${encodeURIComponent(tournament_name)}/matches`
    ),

  getTournamentMatchesById: (tournament_id: number) =>
    apiRequest<ApiMatch[]>(`/api/tournaments/${tournament_id}/matches`),

  getTournamentLeaderboard: (tournament_name: string) =>
    apiRequest<ApiLeaderboardEntry[]>(
      `/api/tournaments/by-name/${encodeURIComponent(tournament_name)}/leaderboard`
    ),

  getTournamentLeaderboardById: (tournament_id: number) =>
    apiRequest<ApiLeaderboardEntry[]>(`/api/tournaments/${tournament_id}/leaderboard`),

  // Teams
  getTeams: () => apiRequest<ApiTeamSummary[]>("/api/teams/list"),

  getTeamProfile: (team_name: string) =>
    apiRequest<ApiTeamDetail>(`/api/teams/by-name/${encodeURIComponent(team_name)}`),

  createTeam: (name: string, captain_username: string) =>
    apiRequest<{ id: number; name: string; captain_id: number }>("/api/teams", {
      method: "POST",
      body: { name, captain_username },
      requiresAuth: true,
    }),

  joinTeam: (team_name: string) =>
    apiRequest("/api/teams/join", {
      method: "POST",
      body: { team_name },
      requiresAuth: true,
    }),

  leaveTeam: (team_name: string, new_captain_username?: string) =>
    apiRequest("/api/teams/leave", {
      method: "POST",
      body: { team_name, new_captain_username },
      requiresAuth: true,
    }),

  removeTeamMember: (team_name: string, username: string) =>
    apiRequest("/api/teams/members", {
      method: "DELETE",
      body: { team_name, username },
      requiresAuth: true,
    }),

  transferCaptain: (team_name: string, new_captain_username: string) =>
    apiRequest("/api/teams/captain", {
      method: "PUT",
      body: { team_name, new_captain_username },
      requiresAuth: true,
    }),

  deleteTeam: (team_name: string) =>
    apiRequest("/api/teams/delete", {
      method: "DELETE",
      body: { team_name },
      requiresAuth: true,
    }),

  // Matches (Legacy + Multi-Format v2)
  createMatch: (
    tournament_name: string,
    team1_name: string,
    team2_name: string,
    round_number = 1
  ) =>
    apiRequest<{ id: number }>("/api/matches", {
      method: "POST",
      body: { tournament_name, team1_name, team2_name, round_number },
      requiresAuth: true,
    }),

  createMatchV2: (
    tournament_id: number,
    payload: {
      participant_a_name?: string | null
      participant_b_name?: string | null
      round_number: number
      best_of?: number
      schedule_time?: string | null
      lobby_name?: string | null
    }
  ) =>
    apiRequest<{ id: number }>(`/api/admin/tournaments/${tournament_id}/matches`, {
      method: "POST",
      body: payload,
      requiresAuth: true,
    }),

  generateBracket: (
    tournament_id: number,
    payload: { round_number?: number; best_of?: number }
  ) =>
    apiRequest<{ created_count: number }>(
      `/api/admin/tournaments/${tournament_id}/matches/generate`,
      {
        method: "POST",
        body: payload,
        requiresAuth: true,
      }
    ),

  updateMatchSchedule: (tournament_name: string, team_name: string, schedule_time: string) =>
    apiRequest("/api/matches/by-name/schedule", {
      method: "PUT",
      body: { tournament_name, team_name, schedule_time },
      requiresAuth: true,
    }),

  updateMatchScheduleById: (match_id: number, schedule_time: string) =>
    apiRequest(`/api/matches/${match_id}/schedule`, {
      method: "PUT",
      body: { schedule_time },
      requiresAuth: true,
    }),

  setMatchResult: (tournament_name: string, team_name: string, winner_team_name: string) =>
    apiRequest("/api/matches/by-name/result", {
      method: "PUT",
      body: { tournament_name, team_name, winner_team_name },
      requiresAuth: true,
    }),

  setH2hMatchResult: (
    match_id: number,
    payload: { winner_name: string; score_a: number; score_b: number }
  ) =>
    apiRequest(`/api/admin/matches/${match_id}/h2h-result`, {
      method: "PUT",
      body: payload,
      requiresAuth: true,
    }),

  saveBrMatchResults: (
    match_id: number,
    results: Array<{ participant_id: number; placement: number | null; kills: number }>
  ) =>
    apiRequest(`/api/admin/matches/${match_id}/br-results`, {
      method: "PUT",
      body: { results },
      requiresAuth: true,
    }),

  deleteMatch: (match_id: number) =>
    apiRequest(`/api/admin/matches/${match_id}`, {
      method: "DELETE",
      requiresAuth: true,
    }),
}
