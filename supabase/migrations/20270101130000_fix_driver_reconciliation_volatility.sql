-- Allow account row locking during driver state reconciliation.
ALTER FUNCTION public.reconcile_my_trip_state() VOLATILE;
