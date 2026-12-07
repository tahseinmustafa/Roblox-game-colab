--!strict
-- Minimal synchronous signal for client and server modules. Handlers run in connect order.

export type Connection = { disconnect: (self: Connection) -> () }

export type Signal<T...> = {
	connect: (self: Signal<T...>, handler: (T...) -> ()) -> Connection,
	fire: (self: Signal<T...>, T...) -> (),
}

local Signal = {}

function Signal.new<T...>(): Signal<T...>
	local handlers: { (T...) -> () } = {}
	local self = {}

	function self.connect(_: any, handler: (T...) -> ()): Connection
		table.insert(handlers, handler)
		local connection = {}
		function connection.disconnect(_: any)
			local index = table.find(handlers, handler)
			if index then
				table.remove(handlers, index)
			end
		end
		return connection :: any
	end

	function self.fire(_: any, ...: T...)
		for _, handler in table.clone(handlers) do
			handler(...)
		end
	end

	return self :: any
end

return Signal
