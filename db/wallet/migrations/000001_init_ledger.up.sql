BEGIN;

-- debit or credit: the two sides of every entry

CREATE TYPE entry_direction AS ENUM('debit','credit');


-- an account is anything that holds money: a user's wallet or a 
-- system account, like the bank account that deposits come from
CREATE TABLE accounts(
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    --thr user from the auth service; NULL for the system accounts

    owner_id uuid,
    name text not null check (name <> ''),
    currency text not null check(currency ~ '^[A-Z]{3}$'),
    normal_balance entry_direction not null,
    created_at timestamptz not null DEFAULT now(),
    unique (id,currency)
);

create index accounts_owner_id_idx on accounts(owner_id);


-- The journel: one row per movement of money
create table transactions(
    id uuid primary key default gen_random_uuid(),
    description text not null,
    created_at timestamptz not null default now()
);

-- one line of a transaction: an amount debited or credited to an account
create table entries (
    id bigint generated always as identity primary key,
    transaction_id uuid not null references transactions(id),
    account_id uuid not null,
    direction entry_direction not null,
    amount bigint not null check (amount>0),
    currency text not null,
    created_at timestamptz not null default now(),
    -- an entry's currency must match its account's currency
    foreign key (account_id,currency) references accounts(id,currency)
);

-- Postgres does not index foreign keys for us
create index entries_transaction_id_idx on entries (transaction_id);
create index entries_account_id_idx on entries(account_id);

-- a transaction must have entries, and its debits must equal its credits
-- in a every currency. Check at COMMIT, once all the entries exists

create function check_transaction_balanced() returns trigger
language plpgsql as $$
declare 
    tx_id uuid;
BEGIN
    if tg_table_name = 'transactions' then
        tx_id := new.id;
    else 
        tx_id := new.transaction_id;
    end if;

    if not exists (select 1 from entries where transaction_id = tx_id) then
        raise exception 'transaction % has no entries', tx_id
            using errcode = 'check_violation';
    end if;

    if exists (
        select 1 from entries where transaction_id = tx_id group by currency having sum(case direction when 'debit' then amount else -amount end) <> 0
    )then
        raise exception 'transaction % is not balanced',tx_id using errcode = 'check_violation';

    end if;

    return null;

end;
$$;

create constraint trigger transactions_balanced
    after insert on transactions
    deferrable initially deferred
    for each row execute function check_transaction_balanced();

create constraint trigger entries_balanced
    after insert on entries
    deferrable initially deferred
    for each row execute function check_transaction_balanced();


-- the ledger is append-only: mistakes are fixed with reversing transaction.
create function forbid_ledger_changes() returns trigger
language plpgsql as $$
begin 
    raise exception '% is append-only, post a reversing transaction instead', tg_table_name
        using errcode = 'restrict_violation';
end;
$$;

create trigger transaction_append_only
    before update or delete on transactions
    for each row execute function forbid_ledger_changes();

create trigger entries_append_only
    before update or delete on entries
    for each row execute function forbid_ledger_changes();


-- balances are derived from entries, never stored
create view account_balances as 
select
    a.id as account_id,
    a.name,
    a.currency,
    coalesce(sum(case when e.direction = a.normal_balance then e.amount else -e.amount end),0)::bigint as balance
from accounts a 
left join entries e on e.account_id = a.id
group by a.id;

commit;
