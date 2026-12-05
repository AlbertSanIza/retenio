import Tasks from '@/components/Tasks'

export default function HomePage() {
    return (
        <div className="absolute inset-0 flex flex-col items-center justify-center">
            <h1 className="text-7xl font-semibold">Retenio</h1>
            <div>
                <Tasks />
            </div>
        </div>
    )
}
