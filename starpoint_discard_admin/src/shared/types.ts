/** Shared types across admin features, mirroring the database schema. */

export type UserRole = 'user' | 'rider' | 'admin';

export type RiderStatus = 'pending' | 'in_review' | 'approved' | 'rejected' | 'suspended';

export type PickupStatus =
  | 'pending'
  | 'claimed'
  | 'en_route'
  | 'arrived'
  | 'collecting'
  | 'completed'
  | 'cancelled'
  | 'failed';

export type PaymentStatus =
  | 'pending'
  | 'processing'
  | 'paid'
  | 'failed'
  | 'refunded'
  | 'cancelled';

export interface AdminProfile {
  id: string;
  role: UserRole;
  full_name: string;
  email: string | null;
  phone: string | null;
  avatar_url: string | null;
  is_active: boolean;
}

export interface PickupRow {
  id: string;
  reference: string;
  status: PickupStatus;
  scheduled_for: string;
  total_price: number;
  payment_method: string;
  created_at: string;
  rider_id: string | null;
  waste_types: { name: string } | null;
  bin_sizes: { name: string } | null;
  addresses: { street: string; locality: string; region: string } | null;
  customer: { full_name: string } | null;
  rider: { full_name: string } | null;
}

export interface RiderRow {
  id: string;
  status: RiderStatus;
  vehicle_type: string;
  vehicle_registration: string | null;
  licence_number: string | null;
  is_online: boolean;
  rating_average: number | null;
  rating_count: number;
  completed_pickups: number;
  rejection_reason: string | null;
  created_at: string;
  profiles: { full_name: string; phone: string | null; email: string | null } | null;
}

export interface IssueRow {
  id: string;
  reference: string;
  subject: string;
  body: string;
  status: 'open' | 'in_progress' | 'resolved' | 'closed';
  resolution: string | null;
  created_at: string;
  profiles: { full_name: string; email: string | null } | null;
}

export interface PayoutRow {
  id: string;
  reference: string;
  amount: number;
  status: 'requested' | 'approved' | 'paid' | 'rejected';
  provider: string | null;
  phone: string | null;
  requested_at: string;
  rider_profiles: { profiles: { full_name: string } | null } | null;
}
